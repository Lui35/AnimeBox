import SwiftUI

struct PlaybackFixture: View {
    @State private var model: AppModel?
    @State private var openedEpisode: Episode?
    private let anime = Anime(id: "16498", name: "Playback prototype")
    private let episodes = [
        Episode(id: "anilist:16498:2", name: "Episode 2 · No segment data"),
        Episode(id: "anilist:16498:1", name: "Episode 1 · The first day")
    ]

    static func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [PlaybackFixtureProtocol.self]
        return URLSession(configuration: config)
    }

    var body: some View {
        VStack(spacing: 20) {
            ForEach(episodes) { episode in
                Button(episode.displayTitle) { openedEpisode = episode }.disabled(model == nil)
            }
        }
        .fullScreenCover(item: $openedEpisode) { episode in
            if let model {
                PlayerSheet(anime: anime, initialEpisode: episode, episodes: episodes, library: model.library,
                            progressStore: model.playbackProgress).environmentObject(model)
            }
        }
        .task {
            let defaults = UserDefaults.standard
            defaults.set("off", forKey: "playback.subtitleLanguage")
            defaults.set(15, forKey: "playback.seekInterval")
            defaults.set(0, forKey: "playback.fullscreen.controlsTimeout")
            defaults.set(true, forKey: "playback.introSkip.enabled")
            defaults.removeObject(forKey: AddonConfiguration.storageKey)
            defaults.removeObject(forKey: "downloads.episodes")
            HomePCSettings.shared.enabled = false
            let api = CatalogAPI(session: Self.session(), manifest: URL(string: "https://fixture.invalid/manifest.json")!)
            let model = AppModel(api: api, defaults: defaults)
            model.playbackProgress.clearAll()
            model.playbackProgress.save(episodeID: episodes[1].id, position: 6, duration: 72)
            self.model = model
        }
        .preferredColorScheme(.dark)
    }
}

private final class PlaybackFixtureProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let url = request.url!
        let text: String
        switch url.host {
        case "api.ani.zip":
            text = #"{"mappings":{"anilist_id":16498,"kitsu_id":7442}}"#
        case "anime-kitsu.strem.fun":
            text = #"{"meta":{"id":"kitsu:7442","imdb_id":"tt2560140","videos":[{"id":"kitsu:7442:1","imdbSeason":2,"imdbEpisode":5},{"id":"kitsu:7442:2","imdbSeason":2,"imdbEpisode":6}]}}"#
        case "api.introdb.app":
            let episode = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "episode" }?.value
            if episode == "5" {
                text = #"{"imdb_id":"tt2560140","is_movie":false,"season":2,"episode":5,"recap":{"start_sec":0,"end_sec":16},"intro":{"start_ms":16000,"end_ms":34000},"outro":{"start_sec":57,"end_sec":72},"post_credits":{"start_sec":68,"end_sec":72}}"#
            } else {
                text = #"{"imdb_id":"tt2560140","is_movie":false,"season":2,"episode":6,"intro":null,"recap":null,"outro":null,"post_credits":null,"no_intro":true,"no_recap":true,"no_outro":true}"#
            }
        case "fixture.invalid":
            if url.path == "/external.srt" {
                text = "1\n00:00:00,100 --> 00:01:10,000\nOnline Arabic fixture"
            } else {
                text = """
                {"streams":[
                  {"url":"http://127.0.0.1:47990/sample.mp4?first","name":"Fixture provider · 1080p","behaviorHints":{"filename":"First release 1080p.mp4","videoSize":1234567,"proxyHeaders":{"request":{"X-AnimeBox-Fixture":"selected, alternate"}}}},
                  {"url":"http://127.0.0.1:47990/sample.mp4?second","name":"Second provider","behaviorHints":{"filename":"Second release.mp4","proxyHeaders":{"request":{"X-AnimeBox-Fixture":"selected, alternate"}}}},
                  {"url":"http://127.0.0.1:47990/missing.mp4","name":"Unavailable provider","behaviorHints":{"filename":"Broken release.mp4"}}
                ]}
                """
            }
        default:
            if url.lastPathComponent == "manifest.json" {
                text = #"{"resources":["subtitles"],"types":["series"],"idPrefixes":["kitsu:"]}"#
            } else if url.host == "opensubtitles-v3.strem.io" {
                text = #"{"subtitles":[{"id":"ar","lang":"ara","name":"Arabic fixture","url":"https://fixture.invalid/external.srt"}]}"#
            } else {
                text = #"{"subtitles":[]}"#
            }
        }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(text.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
