import AVFoundation
import Combine
import CryptoKit
import SwiftUI

struct SubtitleCue: Codable, Equatable, Sendable {
    var start: Double
    var end: Double
    var text: String
}

enum TimedSubtitles {
    static func parse(_ input: String) throws -> [SubtitleCue] {
        let normalized = input.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let cues = normalized.components(separatedBy: "\n\n").compactMap { block -> SubtitleCue? in
            let lines = block.components(separatedBy: "\n")
            guard let i = lines.firstIndex(where: { $0.contains("-->") }) else { return nil }
            let times = lines[i].components(separatedBy: "-->")
            guard times.count == 2, let start = time(times[0]), let end = time(times[1]), end > start else { return nil }
            let text = lines.dropFirst(i + 1).joined(separator: "\n").replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                .replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : SubtitleCue(start: start, end: end, text: text)
        }.sorted { $0.start < $1.start }
        guard !cues.isEmpty else { throw APIError.message("This subtitle format is unsupported. Choose WebVTT/SRT or an embedded track.") }
        return cues
    }
    private static func time(_ input: String) -> Double? {
        guard let value = input.trimmingCharacters(in: .whitespaces).split(separator: " ").first else { return nil }
        let parts = value.replacingOccurrences(of: ",", with: ".").split(separator: ":").compactMap { Double($0) }
        guard (2...3).contains(parts.count), parts.allSatisfy({ $0 >= 0 && $0.isFinite }) else { return nil }
        return parts.reversed().enumerated().reduce(0) { $0 + $1.element * pow(60, Double($1.offset)) }
    }
    static func text(at seconds: Double, cues: [SubtitleCue]) -> String {
        guard seconds.isFinite else { return "" }
        // Search by end time cannot handle overlapping cues, so scan only cues that have begun.
        var low = 0; var high = cues.count
        while low < high { let mid = (low + high) / 2; if cues[mid].start <= seconds { low = mid + 1 } else { high = mid } }
        return cues[..<low].filter { seconds < $0.end }.map(\.text).joined(separator: "\n")
    }
}

struct CachedSubtitle: Codable, Identifiable { var id: String; var language: String; var cues: [SubtitleCue] }
enum SubtitleCache {
    static func location(_ episodeID: String) -> URL {
        let key = SHA256.hash(data: Data(episodeID.utf8)).map { String(format: "%02x", $0) }.joined()
        return URL.applicationSupportDirectory.appending(path: "AnimeBoxSubtitles").appending(path: key + ".json")
    }
    static func load(_ episodeID: String) -> [CachedSubtitle] {
        guard let data = try? Data(contentsOf: location(episodeID)) else { return [] }
        return (try? JSONDecoder().decode([CachedSubtitle].self, from: data)) ?? []
    }
    static func fetch(_ track: StreamSubtitle, episodeID: String) async throws -> CachedSubtitle {
        var request = URLRequest(url: track.url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("text/vtt, application/x-subrip, text/plain", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession(configuration: .ephemeral).data(for: request)
        try CatalogAPI.validate(response)
        guard data.count <= 4 * 1024 * 1024, let text = String(data: data, encoding: .utf8) else { throw APIError.message("Subtitle is too large or is not UTF-8 text.") }
        let cached = CachedSubtitle(id: track.id, language: track.lang, cues: try TimedSubtitles.parse(text))
        var saved = load(episodeID).filter { $0.id != cached.id }; saved.append(cached)
        let url = location(episodeID)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(saved).write(to: url, options: .atomic)
        return cached
    }
}

@MainActor
final class PlaybackTracks: NSObject, ObservableObject, AVPlayerItemLegibleOutputPushDelegate {
    @Published var audio: [AVMediaSelectionOption] = []
    @Published var embedded: [AVMediaSelectionOption] = []
    @Published var external: [StreamSubtitle] = []
    @Published var cached: [CachedSubtitle] = []
    @Published var selectedAudio: String?
    @Published var selectedSubtitle = "off"
    @Published var text = ""
    @Published var error: String?
    private var player: AVPlayer?
    private var output: AVPlayerItemLegibleOutput?
    private var observer: Any?
    private var audioGroup: AVMediaSelectionGroup?
    private var subtitleGroup: AVMediaSelectionGroup?
    private var cues: [SubtitleCue] = []
    private var episodeID = ""
    private var selectionTask: Task<Void, Never>?
    private var revision = UUID()

    func attach(player: AVPlayer, episodeID: String, subtitles: [StreamSubtitle]) async {
        detach()
        self.player = player; self.episodeID = episodeID; external = subtitles; cached = SubtitleCache.load(episodeID)
        guard let item = player.currentItem else { return }
        let currentRevision = revision
        async let audible = try? item.asset.loadMediaSelectionGroup(for: .audible)
        async let legible = try? item.asset.loadMediaSelectionGroup(for: .legible)
        let (a, s) = await (audible, legible)
        guard self.player === player, revision == currentRevision else { return }
        audioGroup = a; subtitleGroup = s; audio = a?.options ?? []; embedded = s?.options ?? []
        selectedAudio = a.flatMap { item.currentMediaSelection.selectedMediaOption(in: $0)?.displayName }
        let output = AVPlayerItemLegibleOutput()
        output.suppressesPlayerRendering = true
        output.setDelegate(self, queue: .main)
        item.add(output); self.output = output
        if let s { item.select(nil, in: s) }
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.1, preferredTimescale: 600), queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self, self.player === player, !self.cues.isEmpty else { return }
                self.text = TimedSubtitles.text(at: time.seconds, cues: self.cues)
            }
        }
    }

    var selectedAudioIndex: Int {
        guard let group = audioGroup, let option = player?.currentItem?.currentMediaSelection.selectedMediaOption(in: group) else { return 0 }
        return audio.firstIndex(of: option) ?? 0
    }

    func selectAudio(_ option: AVMediaSelectionOption) {
        guard let group = audioGroup else { return }
        player?.currentItem?.select(option, in: group); selectedAudio = option.displayName
    }
    func selectEmbedded(_ option: AVMediaSelectionOption) {
        selectionTask?.cancel(); cues = []; text = ""; error = nil
        guard let group = subtitleGroup else { return }
        player?.currentItem?.select(option, in: group); selectedSubtitle = "embedded:" + option.displayName
    }
    func selectCached(_ value: CachedSubtitle) {
        off(); cues = value.cues; selectedSubtitle = value.id
    }
    func selectExternal(_ value: StreamSubtitle) {
        off(); selectedSubtitle = value.id
        let currentRevision = revision; let id = episodeID
        selectionTask = Task {
            do {
                let result = try await SubtitleCache.fetch(value, episodeID: id)
                guard !Task.isCancelled, revision == currentRevision else { return }
                cues = result.cues; cached = SubtitleCache.load(id)
            } catch {
                guard !Task.isCancelled, revision == currentRevision else { return }
                self.error = "Could not load subtitles. Use an embedded track or another VTT/SRT subtitle."
            }
        }
    }
    func off() {
        selectionTask?.cancel(); cues = []; text = ""; error = nil; selectedSubtitle = "off"
        if let group = subtitleGroup { player?.currentItem?.select(nil, in: group) }
    }
    func detach() {
        revision = UUID(); off()
        if let output { player?.currentItem?.remove(output) }
        if let observer { player?.removeTimeObserver(observer) }
        output = nil; observer = nil; player = nil; audio = []; embedded = []; external = []; cached = []
        audioGroup = nil; subtitleGroup = nil
    }
    nonisolated func legibleOutput(_ output: AVPlayerItemLegibleOutput, didOutputAttributedStrings strings: [NSAttributedString], nativeSampleBuffers: [Any], forItemTime itemTime: CMTime) {
        let value = strings.map(\.string).joined(separator: "\n")
        Task { @MainActor in
            guard self.output === output, self.selectedSubtitle.hasPrefix("embedded:") else { return }
            self.text = value
        }
    }
}

struct PlaybackTrackMenus: View {
    @ObservedObject var tracks: PlaybackTracks
    var body: some View {
        Menu("Audio") {
            if tracks.audio.isEmpty { Text("No alternate audio tracks in this source") }
            ForEach(Array(tracks.audio.enumerated()), id: \.offset) { _, option in
                Button { tracks.selectAudio(option) } label: {
                    if tracks.selectedAudio == option.displayName { Label(option.displayName, systemImage: "checkmark") } else { Text(option.displayName) }
                }
            }
        }
        Menu("Subtitles") {
            Button("Off") { tracks.off() }
            ForEach(Array(tracks.embedded.enumerated()), id: \.offset) { _, option in Button(option.displayName) { tracks.selectEmbedded(option) } }
            ForEach(tracks.external) { option in Button(option.lang.uppercased() + " · Online") { tracks.selectExternal(option) } }
            ForEach(tracks.cached.filter { c in !tracks.external.contains { $0.id == c.id } }) { option in
                Button(option.language.uppercased() + " · Saved") { tracks.selectCached(option) }
            }
            if tracks.embedded.isEmpty && tracks.external.isEmpty && tracks.cached.isEmpty { Text("No subtitle tracks in this source") }
            if let error = tracks.error { Text(error) }
        }
    }
}

struct SubtitleOverlay: View {
    @ObservedObject var tracks: PlaybackTracks
    var body: some View {
        VStack { Spacer(); if !tracks.text.isEmpty {
            Text(tracks.text).font(.system(size: 20, weight: .semibold)).multilineTextAlignment(.center)
                .foregroundStyle(.white).padding(.horizontal, 10).padding(.vertical, 4)
                .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 5)).padding(.bottom, 70)
        } }.padding(.horizontal, 16).allowsHitTesting(false).accessibilityHidden(true)
    }
}
