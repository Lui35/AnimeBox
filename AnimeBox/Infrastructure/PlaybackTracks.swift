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

struct CachedSubtitle: Codable, Identifiable { var id: String; var language: String; var cues: [SubtitleCue]; var releaseKey: String? = nil; var name: String? = nil; var match: SubtitleMatch? = nil; var providerID: String? = nil; var providerName: String? = nil }
enum SubtitleCache {
    static func location(_ episodeID: String) -> URL {
        let key = SHA256.hash(data: Data(episodeID.utf8)).map { String(format: "%02x", $0) }.joined()
        return URL.applicationSupportDirectory.appending(path: "AnimeBoxSubtitles").appending(path: key + ".json")
    }
    static func load(_ episodeID: String) -> [CachedSubtitle] {
        guard let data = try? Data(contentsOf: location(episodeID)) else { return [] }
        return (try? JSONDecoder().decode([CachedSubtitle].self, from: data)) ?? []
    }
    static func fetch(_ track: StreamSubtitle, episodeID: String, releaseKey: String? = nil, session: URLSession = URLSession(configuration: .ephemeral)) async throws -> CachedSubtitle {
        var request = URLRequest(url: track.url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("text/vtt, application/x-subrip, text/plain", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        try CatalogAPI.validate(response)
        guard data.count <= 4 * 1024 * 1024, let text = String(data: data, encoding: .utf8) else { throw APIError.message("Subtitle is too large or is not UTF-8 text.") }
        let cached = CachedSubtitle(id: track.id, language: track.lang, cues: try TimedSubtitles.parse(text), releaseKey: releaseKey, name: track.name, match: track.match, providerID: track.providerID, providerName: track.providerName)
        var saved = load(episodeID).filter { $0.id != cached.id || $0.releaseKey != releaseKey }; saved.append(cached)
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
    @Published var audioNotice: String?
    @Published var subtitleStatus: String?
    @Published var isFindingSubtitles = false
    @Published private(set) var providerStatuses: [SubtitleProviderStatus] = []
    @Published private(set) var hasAllOnlineResults = false
    @Published private(set) var timing = SubtitleTiming()
    @Published private(set) var syncAnchor: SubtitleTiming.Anchor?
    @Published private(set) var isLoadingSubtitle = false
    @Published private(set) var subtitleCues: [SubtitleCue] = []
    @Published private(set) var presentationSize = CGSize.zero
    private let subtitleSession: URLSession
    init(subtitleSession: URLSession = URLSession(configuration: .ephemeral)) { self.subtitleSession = subtitleSession; super.init() }
    private var player: AVPlayer?
    private var output: AVPlayerItemLegibleOutput?
    private var observer: Any?
    private var readinessObserver: NSKeyValueObservation?
    private var sizeObserver: NSKeyValueObservation?
    private var requestedAudio: AVMediaSelectionOption?
    private var requestedSubtitle: AVMediaSelectionOption?
    private var audioGroup: AVMediaSelectionGroup?
    private var subtitleGroup: AVMediaSelectionGroup?
    private var cues: [SubtitleCue] = []
    private var episodeID = ""
    private var releaseKey: String?
    private var savedSelection: String?
    private var preferredSubtitle = "ar"
    private var userChoseSubtitle = false
    private(set) var userChoseAudio = false
    private var selectionTask: Task<Void, Never>?
    private var revision = UUID()

    func attach(player: AVPlayer, episodeID: String, subtitles: [StreamSubtitle], releaseKey: String? = nil) async {
        detach()
        self.player = player; self.episodeID = episodeID; self.releaseKey = releaseKey
        savedSelection = SubtitleTimingStore.selected(episode: episodeID, release: releaseKey)
        external = subtitles
        cached = SubtitleCache.load(episodeID).filter { $0.releaseKey == releaseKey }
        preferredSubtitle = PlaybackPreferences.subtitleLanguage()
        guard let item = player.currentItem else { return }
        player.appliesMediaSelectionCriteriaAutomatically = true
        if let language = TrackLanguage.normalized(PlaybackPreferences.audioLanguage()) {
            player.setMediaSelectionCriteria(AVPlayerMediaSelectionCriteria(preferredLanguages: [language], preferredMediaCharacteristics: nil), forMediaCharacteristic: .audible)
        }
        let currentRevision = revision
        sizeObserver = item.observe(\.presentationSize, options: [.initial, .new]) { [weak self] item, _ in
            let size = item.presentationSize
            Task { @MainActor in
                guard let self, self.revision == currentRevision else { return }
                self.presentationSize = size
            }
        }
        async let audible = try? item.asset.loadMediaSelectionGroup(for: .audible)
        async let legible = try? item.asset.loadMediaSelectionGroup(for: .legible)
        let (a, s) = await (audible, legible)
        guard self.player === player, revision == currentRevision else { return }
        audioGroup = a; subtitleGroup = s; audio = a?.options ?? []; embedded = s?.options ?? []
        selectedAudio = a?.defaultOption?.displayName
        let preferredAudio = PlaybackPreferences.audioLanguage()
        if let option = audio.first(where: { Self.matches($0, language: preferredAudio) && !$0.hasMediaCharacteristic(.describesVideoForAccessibility) })
            ?? audio.first(where: { Self.matches($0, language: preferredAudio) }) { selectAudio(option, userInitiated: false) }
        else if TrackLanguage.normalized(preferredAudio) != nil, !audio.isEmpty {
            audioNotice = "\(TrackLanguage.name(preferredAudio)) audio is not playable in this release. Choose another source or use Home PC."
        }
        let output = AVPlayerItemLegibleOutput()
        output.suppressesPlayerRendering = true
        output.setDelegate(self, queue: .main)
        item.add(output); self.output = output
        requestedSubtitle = nil
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.1, preferredTimescale: 600), queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self, self.player === player, !self.cues.isEmpty else { return }
                self.refreshText(at: time.seconds)
            }
        }
        applyPreferredSubtitles()
        readinessObserver = item.observe(\.status, options: [.initial, .new]) { [weak self] observed, _ in
            guard observed.status == .readyToPlay else { return }
            Task { @MainActor in
                guard let self, self.player === player, self.revision == currentRevision else { return }
                // Apply the latest choices once initialization finishes; locale defaults must not replace them.
                player.appliesMediaSelectionCriteriaAutomatically = false
                if let group = self.audioGroup, let requested = self.requestedAudio { item.select(requested, in: group) }
                if let group = self.subtitleGroup { item.select(self.requestedSubtitle, in: group) }
            }
        }
    }

    static func matches(_ option: AVMediaSelectionOption, language: String) -> Bool {
        TrackLanguage.matches(option.extendedLanguageTag ?? option.locale?.identifier, name: option.displayName, preferred: language)
    }
    var needsSubtitleLookup: Bool {
        PlaybackPreferences.subtitleAddonEnabled && TrackLanguage.normalized(preferredSubtitle) != nil && !userChoseSubtitle
            && !embedded.contains(where: { Self.matches($0, language: preferredSubtitle) })
            && !cached.contains(where: { TrackLanguage.matches($0.language, preferred: preferredSubtitle) })
            && !external.contains(where: { TrackLanguage.matches($0.lang, preferred: preferredSubtitle) })
    }
    func addOnlineSubtitles(_ values: [StreamSubtitle], includesAllLanguages: Bool = false, isComplete: Bool = true) {
        hasAllOnlineResults = hasAllOnlineResults || (includesAllLanguages && isComplete)
        for value in values {
            if let index = external.firstIndex(where: { $0.url == value.url }) {
                var updated = value; updated.id = external[index].id; external[index] = updated
            } else { external.append(value) }
        }
        external = external.enumerated().sorted {
            let a = $0.element.match?.rank ?? 2, b = $1.element.match?.rank ?? 2
            return a == b ? $0.offset < $1.offset : a < b
        }.map(\.element)
        if isComplete { isFindingSubtitles = false }
        subtitleStatus = external.isEmpty && isComplete ? "No subtitle results were found for this episode." : nil
        if !userChoseSubtitle { applyPreferredSubtitles() }
    }
    func beginSubtitleSearch(_ providers: [SubtitleProvider]) {
        isFindingSubtitles = true; subtitleStatus = nil
        providerStatuses = providers.map { .init(id: $0.id, name: $0.name) }
        let enabled = Set(providers.map(\.id))
        external.removeAll { $0.providerID.map { !enabled.contains($0) } ?? false }
    }
    func receiveProvider(_ result: SubtitleProviderResult) {
        if let index = providerStatuses.firstIndex(where: { $0.id == result.id }) {
            providerStatuses[index].count = result.tracks.count; providerStatuses[index].failed = result.failed
        }
        guard !result.failed else { return }
        external.removeAll { track in track.providerID == result.id && !result.tracks.contains(where: { $0.url == track.url }) }
        addOnlineSubtitles(result.tracks, isComplete: false)
    }
    func failSubtitleSearch() {
        for index in providerStatuses.indices where providerStatuses[index].count == nil { providerStatuses[index].failed = true }
        isFindingSubtitles = false
        subtitleStatus = "Online subtitles are unavailable. Try again or choose an existing track."
    }
    func addPreferredCachedSubtitle(_ value: CachedSubtitle) {
        providerStatuses = []
        cached.removeAll { $0.id == value.id }; cached.append(value)
        isFindingSubtitles = false
        if !userChoseSubtitle { applyPreferredSubtitles() }
    }
    private func applyPreferredSubtitles() {
        guard TrackLanguage.normalized(preferredSubtitle) != nil else { return }
        if let savedSelection {
            if savedSelection == "off" { off(userInitiated: false); return }
            if let option = embedded.first(where: { "embedded:" + $0.displayName == savedSelection }) { selectEmbedded(option, userInitiated: false); return }
            if let value = cached.first(where: { $0.id == savedSelection }) { selectCached(value, userInitiated: false); return }
            if let value = external.first(where: { $0.id == savedSelection }) { selectExternal(value, userInitiated: false); return }
        }
        if let option = embedded.first(where: { Self.matches($0, language: preferredSubtitle) }) { selectEmbedded(option, userInitiated: false) }
        else {
            let saved = cached.filter { TrackLanguage.matches($0.language, preferred: preferredSubtitle) }.min { ($0.match?.rank ?? 2) < ($1.match?.rank ?? 2) }
            let online = external.first { TrackLanguage.matches($0.lang, preferred: preferredSubtitle) }
            if let online, (online.match?.rank ?? 1) < (saved?.match?.rank ?? (saved == nil ? 3 : 2)) { selectExternal(online, userInitiated: false) }
            else if let saved { selectCached(saved, userInitiated: false) }
            else if let online { selectExternal(online, userInitiated: false) }
        }
    }
    var selectedAudioIndex: Int {
        if let requestedAudio { return audio.firstIndex(of: requestedAudio) ?? 0 }
        guard let group = audioGroup, let item = player?.currentItem, item.status == .readyToPlay,
              let option = item.currentMediaSelection.selectedMediaOption(in: group) else { return 0 }
        return audio.firstIndex(of: option) ?? 0
    }
    var selectedAudioLanguage: String? {
        guard let group = audioGroup, let item = player?.currentItem,
              let option = requestedAudio ?? (item.status == .readyToPlay ? item.currentMediaSelection.selectedMediaOption(in: group) : nil) else { return nil }
        return TrackLanguage.normalized(option.extendedLanguageTag ?? option.locale?.identifier) ?? ["ja", "en", "ar"].first { Self.matches(option, language: $0) }
    }
    func selectAudio(_ option: AVMediaSelectionOption, userInitiated: Bool = true) {
        userChoseAudio = userChoseAudio || userInitiated
        guard let group = audioGroup else { return }
        requestedAudio = option
        if userInitiated { audioNotice = nil }
        if let item = player?.currentItem, item.status == .readyToPlay { item.select(option, in: group) }; selectedAudio = option.displayName
    }
    func selectEmbedded(_ option: AVMediaSelectionOption, userInitiated: Bool = true) {
        selectionTask?.cancel(); cues = []; subtitleCues = []; text = ""; error = nil
        timing = .init(); syncAnchor = nil; isLoadingSubtitle = false
        userChoseSubtitle = userChoseSubtitle || userInitiated
        guard let group = subtitleGroup else { return }
        requestedSubtitle = option
        if let item = player?.currentItem, item.status == .readyToPlay { item.select(option, in: group) }; selectedSubtitle = "embedded:" + option.displayName
        if userInitiated { rememberSelection(selectedSubtitle) }
    }
    func selectCached(_ value: CachedSubtitle, userInitiated: Bool = true) {
        guard value.releaseKey == releaseKey else { error = "These subtitles belong to another playback release."; return }
        off(userInitiated: false); userChoseSubtitle = userChoseSubtitle || userInitiated
        cues = value.cues; subtitleCues = value.cues; selectedSubtitle = value.id
        if !cached.contains(where: { $0.id == value.id }) { cached.append(value) }
        restoreTiming(); refreshText()
        if userInitiated { rememberSelection(value.id) }
    }
    func selectExternal(_ value: StreamSubtitle, userInitiated: Bool = true) {
        off(userInitiated: false); userChoseSubtitle = userChoseSubtitle || userInitiated; selectedSubtitle = value.id
        isLoadingSubtitle = true
        let currentRevision = revision; let id = episodeID; let key = releaseKey
        selectionTask = Task {
            do {
                let result = try await SubtitleCache.fetch(value, episodeID: id, releaseKey: key, session: subtitleSession)
                guard !Task.isCancelled, revision == currentRevision else { return }
                cues = result.cues; subtitleCues = result.cues; cached = SubtitleCache.load(id).filter { $0.releaseKey == key }
                isLoadingSubtitle = false; restoreTiming(); refreshText()
                if userInitiated { rememberSelection(value.id) }
            } catch {
                guard !Task.isCancelled, revision == currentRevision else { return }
                self.error = "Could not load subtitles. Choose another track or subtitle release."
                isLoadingSubtitle = false
            }
        }
    }
    func off(userInitiated: Bool = true) {
        selectionTask?.cancel(); cues = []; subtitleCues = []; text = ""; error = nil; selectedSubtitle = "off"
        timing = .init(); syncAnchor = nil; isLoadingSubtitle = false
        userChoseSubtitle = userChoseSubtitle || userInitiated
        if userInitiated { rememberSelection("off") }
        requestedSubtitle = nil
        if let group = subtitleGroup, let item = player?.currentItem, item.status == .readyToPlay { item.select(nil, in: group) }
    }
    var canAdjustTiming: Bool { !subtitleCues.isEmpty && !selectedSubtitle.hasPrefix("embedded:") }
    private func rememberSelection(_ id: String) {
        savedSelection = id
        SubtitleTimingStore.select(id, episode: episodeID, release: releaseKey)
    }
    var selectedSubtitleName: String {
        if selectedSubtitle == "off" { return "Off" }
        if selectedSubtitle.hasPrefix("embedded:") { return String(selectedSubtitle.dropFirst(9)) + " · Embedded" }
        if let value = external.first(where: { $0.id == selectedSubtitle }) { return value.name ?? TrackLanguage.name(value.lang) }
        if let value = cached.first(where: { $0.id == selectedSubtitle }) { return value.name ?? TrackLanguage.name(value.language) }
        return "Text subtitles"
    }
    func adjustTiming(by seconds: Double) {
        guard canAdjustTiming else { return }
        var value = timing; value.offset = min(3600, max(-3600, value.offset + seconds))
        setTiming(value)
    }
    func resetTiming() { guard canAdjustTiming else { return }; syncAnchor = nil; setTiming(.init()) }
    @discardableResult func align(cue: SubtitleCue, at videoTime: Double, correctDrift: Bool) -> Bool {
        guard canAdjustTiming, videoTime.isFinite, videoTime >= 0 else { return false }
        let anchor = SubtitleTiming.Anchor(subtitleTime: cue.start, videoTime: videoTime)
        if correctDrift {
            guard let first = syncAnchor, let value = SubtitleTiming.aligning(first: first, second: anchor), value.isValid else {
                error = "Choose a matching line at least a minute after the first point. If the edit differs, try another subtitle release."
                return false
            }
            setTiming(value)
        } else {
            let value = SubtitleTiming.aligning(subtitleTime: cue.start, videoTime: videoTime)
            guard value.isValid else { return false }
            syncAnchor = anchor; setTiming(value)
        }
        return true
    }
    private func restoreTiming() {
        timing = SubtitleTimingStore.load(episode: episodeID, release: releaseKey, subtitle: selectedSubtitle)
    }
    private func setTiming(_ value: SubtitleTiming) {
        guard value.isValid else { return }
        timing = value; error = nil
        SubtitleTimingStore.save(value, episode: episodeID, release: releaseKey, subtitle: selectedSubtitle)
        refreshText()
    }
    func refreshText(at seconds: Double? = nil) {
        guard !cues.isEmpty else { return }
        text = TimedSubtitles.text(at: timing.subtitleTime(at: seconds ?? player?.currentTime().seconds ?? 0), cues: cues)
    }
    func detach() {
        revision = UUID(); off(userInitiated: false)
        if let output { player?.currentItem?.remove(output) }
        if let observer { player?.removeTimeObserver(observer) }
        readinessObserver = nil; requestedAudio = nil; requestedSubtitle = nil
        sizeObserver = nil; presentationSize = .zero
        output = nil; observer = nil; player = nil; audio = []; embedded = []; external = []; cached = []
        audioGroup = nil; subtitleGroup = nil; audioNotice = nil; subtitleStatus = nil; isFindingSubtitles = false; userChoseSubtitle = false; userChoseAudio = false
        hasAllOnlineResults = false
        providerStatuses = []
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
    var findSubtitles: (() -> Void)? = nil
    var body: some View {
        Menu("Audio") {
            if tracks.audio.isEmpty { Text("No alternate audio tracks in this source") }
            ForEach(Array(tracks.audio.enumerated()), id: \.offset) { _, option in
                Button { tracks.selectAudio(option) } label: {
                    if tracks.selectedAudio == option.displayName { Label(option.displayName, systemImage: "checkmark") } else { Text(option.displayName) }
                }
            }
            if let notice = tracks.audioNotice { Text(notice) }
        }
        Menu("Subtitles") {
            Button("Off") { tracks.off() }
            ForEach(Array(tracks.embedded.enumerated()), id: \.offset) { _, option in Button(option.displayName) { tracks.selectEmbedded(option) } }
            ForEach(tracks.external) { option in
                Button([TrackLanguage.name(option.lang), option.name ?? "Online"].joined(separator: " · ")) { tracks.selectExternal(option) }
            }
            ForEach(tracks.cached.filter { c in !tracks.external.contains { $0.id == c.id } }) { option in
                Button([TrackLanguage.name(option.language), "Saved", option.name].compactMap { $0 }.joined(separator: " · ")) { tracks.selectCached(option) }
            }
            if let findSubtitles, PlaybackPreferences.subtitleLanguage() != "off" {
                Button(tracks.isFindingSubtitles ? "Finding subtitles…" : "Find \(TrackLanguage.name(PlaybackPreferences.subtitleLanguage())) subtitles", action: findSubtitles)
                    .disabled(tracks.isFindingSubtitles)
            }
            if let status = tracks.subtitleStatus { Text(status) }
            if let error = tracks.error { Text(error) }
        }
    }
}

struct SubtitleOverlay: View {
    @ObservedObject var tracks: PlaybackTracks
    var controlsVisible = true
    var extraControlsClearance: CGFloat = 0
    @AppStorage("playback.subtitleSize") private var subtitleSize = 20.0
    @AppStorage("playback.subtitlePosition") private var position = 0.9
    @AppStorage("playback.subtitleAlignment") private var alignment = "center"
    @AppStorage("playback.videoFit") private var videoFit = "fit"
    @ScaledMetric(relativeTo: .body) private var scaledSize = 20.0
    @State private var textHeight: CGFloat = 30
    var body: some View {
        GeometryReader { geometry in
            let rect = SubtitlePlacement.videoRect(container: geometry.size, video: tracks.presentationSize, fills: videoFit == "fill")
            if !tracks.text.isEmpty, rect.width > 24, rect.height > 16 {
                Text(tracks.text)
                    .font(.system(size: scaledSize * min(44, max(12, subtitleSize)) / 20, weight: .semibold))
                    .multilineTextAlignment(alignment == "left" ? .leading : alignment == "right" ? .trailing : .center)
                    .foregroundStyle(.white).padding(.horizontal, 10).padding(.vertical, 4)
                    .background {
                        GeometryReader { text in
                            Color.clear.preference(key: SubtitleHeightKey.self, value: text.size.height)
                        }
                    }
                    .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 5))
                    .onPreferenceChange(SubtitleHeightKey.self) { textHeight = $0 }
                    .frame(width: rect.width - 24, alignment: alignment == "left" ? .leading : alignment == "right" ? .trailing : .center)
                    .position(x: rect.midX, y: SubtitlePlacement.centerY(fraction: position, rect: rect, textHeight: textHeight,
                        controlsBottom: controlsVisible ? geometry.size.height - 160 - extraControlsClearance : nil))
            }
        }.clipped().allowsHitTesting(false).accessibilityHidden(true)
    }
}
private struct SubtitleHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 30
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
