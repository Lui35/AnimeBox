import SwiftUI

struct PlaybackFixture: View {
    @State private var model: AppModel?
    @State private var presented = false
    @State private var error: String?
    let anime = Anime(id: "16498", name: "Playback prototype")
    let episode = Episode(id: "anilist:16498:1", name: "Episode 1")
    var body: some View {
        VStack(spacing: 24) {
            if let error { Text(error) }
            Button("Open test episode") { presented = true }.disabled(model == nil)
            if let model {
                Text("Saved resume: \(Int(model.playbackProgress.progress(for: episode.id)?.position ?? 0))")
            }
        }
        .fullScreenCover(isPresented: $presented) {
            if let model {
                PlayerSheet(anime: anime, initialEpisode: episode, episodes: [episode], library: model.library, progressStore: model.playbackProgress)
                    .environmentObject(model)
            }
        }
        .task {
            do {
                let defaults = UserDefaults.standard
                defaults.set("off", forKey: "playback.anime4k.mode")
                defaults.set("ar", forKey: "playback.subtitleLanguage")
                defaults.set(20.0, forKey: "playback.subtitleSize")
                defaults.set(0.9, forKey: "playback.subtitlePosition")
                defaults.set("center", forKey: "playback.subtitleAlignment")
                defaults.set(false, forKey: "playback.subtitleReplayOnChange")
                defaults.removeObject(forKey: AddonConfiguration.storageKey)
                defaults.removeObject(forKey: SubtitleTimingStore.selectionKey(episode: episode.id, release: "ui-release"))
                defaults.set("fit", forKey: "playback.videoFit")
                for id in ["ui-ar-a", "ui-ar-b"] { defaults.removeObject(forKey: SubtitleTimingStore.key(episode: episode.id, release: "ui-release", subtitle: id)) }
                let directory = URL.applicationSupportDirectory.appending(path: "EpisodeDownloads")
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let file = directory.appending(path: "fixture.mp4")
                if !FileManager.default.fileExists(atPath: file.path) {
                    let (data, _) = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:47990/sample.mp4")!)
                    try data.write(to: file)
                }
                var record = EpisodeDownload(anime: anime, episode: episode, catalogPosition: 0, finalCanonEpisode: episode)
                record.relativePath = "fixture.mp4"; record.status = .ready
                record.sourceReleaseKey = "ui-release"
                if ProcessInfo.processInfo.arguments.contains("--startup-failure-fixture") {
                    defaults.removeObject(forKey: "downloads.episodes")
                } else {
                    defaults.set(try JSONEncoder().encode([record.id: record]), forKey: "downloads.episodes")
                }
                let subtitles = [
                    CachedSubtitle(id: "ui-ar-a", language: "ar", cues: [.init(start: 0, end: 30, text: "مرحباً بكم في أنمي بوكس")], releaseKey: "ui-release", name: "Release A · Arabic", match: .filename),
                    CachedSubtitle(id: "ui-ar-b", language: "ar", cues: [.init(start: 3, end: 30, text: "هذه ترجمة الإصدار الآخر")], releaseKey: "ui-release", name: "Release B · Arabic", match: .unverified)
                ]
                let subtitleFile = SubtitleCache.location(episode.id)
                try FileManager.default.createDirectory(at: subtitleFile.deletingLastPathComponent(), withIntermediateDirectories: true)
                if ProcessInfo.processInfo.arguments.contains("--progressive-subtitles-fixture") {
                    try? FileManager.default.removeItem(at: subtitleFile)
                } else {
                    try JSONEncoder().encode(subtitles).write(to: subtitleFile)
                }
                let config = URLSessionConfiguration.ephemeral
                config.protocolClasses = [PlaybackFixtureProtocol.self]
                let api = CatalogAPI(session: URLSession(configuration: config), manifest: URL(string: "https://fixture.invalid/manifest.json")!)
                let model = AppModel(api: api, defaults: defaults)
                let info = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:47990/pairing")!).0
                let pairing = try JSONDecoder().decode([String: String].self, from: info)
                try HomePCSettings.shared.pair(HomePCPairing(link: pairing["link"]!))
                HomePCSettings.shared.enabled = false
                HomePCSettings.shared.resolution = "1080"
                model.playbackProgress.clearAll()
                self.model = model
            } catch { self.error = error.localizedDescription }
        }
    }
}

final class PlaybackFixtureProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let text: String
        if ["opensubtitles-v3.strem.io", "opensubtitles.stremio.homes", "subsense.nepiraw.com"].contains(request.url?.host ?? "") {
            if request.url?.lastPathComponent == "manifest.json" {
                text = #"{"resources":["subtitles"],"types":["series"],"idPrefixes":["kitsu:"]}"#
            } else if request.url?.host == "opensubtitles-v3.strem.io",
                      ProcessInfo.processInfo.arguments.contains("--progressive-subtitles-fixture") {
                Thread.sleep(forTimeInterval: 4)
                text = #"{"subtitles":[{"id":"ar","lang":"ara","name":"Arabic sample","url":"https://example.invalid/ar.srt"},{"id":"en","lang":"eng","name":"English sample","url":"https://example.invalid/en.srt"}]}"#
            } else {
                text = #"{"subtitles":[]}"#
            }
        } else if request.url?.host == "api.ani.zip" {
            text = #"{"mappings":{"anilist_id":16498,"kitsu_id":7442}}"#
        } else if request.url?.host == "fixture.invalid", ProcessInfo.processInfo.arguments.contains("--startup-failure-fixture") {
            // Keep startup visible long enough for the test to inspect the empty player controls.
            Thread.sleep(forTimeInterval: 3)
            text = #"{"streams":[{"url":"https://first-source.invalid/episode.mp4","name":"Broken first release"},{"url":"https://second-source.invalid/episode.mp4","name":"Other release"}]}"#
        } else if request.url?.host == "fixture.invalid" {
            text = #"{"streams":[{"url":"https://example.invalid/sample.mp4","name":"Generated fixture"}]}"#
        } else { text = #"{"data":{"Media":{"id":16498,"idMal":16498,"title":{"english":"Fixture"}}}}"# }
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(text.utf8)); client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
