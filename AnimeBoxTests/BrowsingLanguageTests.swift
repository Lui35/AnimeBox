import AVFoundation
import XCTest
@testable import AnimeBox

final class BrowsingLanguageTests: XCTestCase {
    private var originalAudio: Any?
    private var originalSubtitles: Any?
    override func setUp() {
        originalAudio = UserDefaults.standard.object(forKey: "playback.audioLanguage")
        originalSubtitles = UserDefaults.standard.object(forKey: "playback.subtitleLanguage")
        UserDefaults.standard.set("ja", forKey: "playback.audioLanguage")
        UserDefaults.standard.set("ar", forKey: "playback.subtitleLanguage")
    }
    override func tearDown() {
        UserDefaults.standard.set(originalAudio, forKey: "playback.audioLanguage")
        UserDefaults.standard.set(originalSubtitles, forKey: "playback.subtitleLanguage")
    }
    func testPublicArabicSubtitleProviderIfRequested() async throws {
        let flag = URL.documentsDirectory.appending(path: "PublicSubtitleProbe.flag")
        guard FileManager.default.fileExists(atPath: flag.path) else { throw XCTSkip("Live public subtitle test was not requested") }
        defer { try? FileManager.default.removeItem(at: flag) }
        let rows = try await CatalogAPI.live.subtitleSources(epID: "anilist:97940:1", source: nil, manifest: SubtitleAddons.defaultManifest, language: "ar")
        let subtitle = try XCTUnwrap(rows.first)
        XCTAssertTrue(TrackLanguage.matches(subtitle.lang, preferred: "ar"))
        let episodeID = "fixture:public-arabic-subtitle"
        defer { try? FileManager.default.removeItem(at: SubtitleCache.location(episodeID)) }
        let cached = try await SubtitleCache.fetch(subtitle, episodeID: episodeID)
        XCTAssertFalse(cached.cues.isEmpty)
    }
    func testEpisodeDisplayUsesIdentityInsteadOfLongTitle() {
        let episode = Episode(id: "anilist:97940:29", name: "Episode 29 · A very long title with the year 2025")
        XCTAssertEqual(episode.displayTitle, "Episode 29")
        let episodes = [Episode(id: "anilist:97940:30", name: "Next"), episode]
        let classified = episodes.applying([29: .init(filler: true, recap: false)])
        XCTAssertTrue(classified[1].isFiller)
        XCTAssertEqual(classified[0].episodeTypeLabel, "Episode", "Missing metadata must not be declared canon")
    }
    func testPublishedFallbackFillerAndMixedCanonAreDistinct() {
        let flags = FillerFallbacks.entries(malID: 34572)
        XCTAssertTrue(flags[29]?.filler == true)
        XCTAssertTrue(flags[2]?.filler == false, "Mixed canon/filler must not skip story content")
        XCTAssertNil(flags[10_000])
    }
    func testJapaneseAndArabicAliasesAndReleaseHints() {
        for value in ["ja", "jpn", "ja-JP", "Japanese"] { XCTAssertEqual(TrackLanguage.normalized(value), "ja") }
        for value in ["ar", "ara", "ar-SA", "Arabic"] { XCTAssertTrue(TrackLanguage.matches(value, preferred: "ar")) }
        XCTAssertTrue(TrackLanguage.matches(nil, name: "Original Japanese stereo", preferred: "ja"))
        XCTAssertFalse(TrackLanguage.matches("eng", name: "Japanese Commentary", preferred: "ja"))
    }
    func testSubtitleMappingUsesExplicitIMDbNumberingAndRejectsGuessing() throws {
        let data = Data(#"{"id":"kitsu:13209","imdb_id":"tt7441658","videos":[{"id":"kitsu:13209:52","imdbSeason":1,"imdbEpisode":52}]}"#.utf8)
        let metadata = try JSONDecoder().decode(SubtitleAddons.KitsuMeta.self, from: data)
        XCTAssertEqual(try SubtitleAddons.imdbVideoID(key: .init(mediaID: 97940, number: 52), kitsuID: 13209, metadata: metadata), "tt7441658:1:52")
        XCTAssertThrowsError(try SubtitleAddons.imdbVideoID(key: .init(mediaID: 97940, number: 53), kitsuID: 13209, metadata: metadata))
        XCTAssertThrowsError(try SubtitleAddons.imdbVideoID(key: .init(mediaID: 97940, number: 52), kitsuID: 7442, metadata: metadata))
    }
    func testSubtitleRequestEncodesHintsAndNeverContainsMediaURL() throws {
        let media = URL(string: "https://video.example/private-token/file.mkv?auth=private")!
        let source = StreamCandidate(url: media, title: "", subtitles: [], headers: [:], filename: "[Group] حلقة & ? # + / 52.mkv", videoHash: "0123456789abcdef", videoSize: 123456)
        let url = SubtitleAddons.subtitleURL(manifest: SubtitleAddons.defaultManifest, videoID: "tt7441658:1:52", source: source)
        XCTAssertEqual(url.host, "opensubtitles-v3.strem.io")
        XCTAssertFalse(url.absoluteString.contains("private-token")); XCTAssertFalse(url.absoluteString.contains("auth=private"))
        XCTAssertTrue(url.absoluteString.contains("videoHash=0123456789abcdef"))
        XCTAssertTrue(url.absoluteString.contains("%26")); XCTAssertTrue(url.absoluteString.contains("%3F")); XCTAssertTrue(url.absoluteString.contains("%2F"))
        XCTAssertNil(URLComponents(url: url, resolvingAgainstBaseURL: false)?.fragment)
    }

    @MainActor func testNativeJapaneseDefaultAndLateSubtitlesDoNotOverrideManualChoice() async throws {
        let oldAudio = UserDefaults.standard.object(forKey: "playback.audioLanguage")
        let oldSubs = UserDefaults.standard.object(forKey: "playback.subtitleLanguage")
        UserDefaults.standard.set("ja", forKey: "playback.audioLanguage")
        UserDefaults.standard.set("ar", forKey: "playback.subtitleLanguage")
        defer { UserDefaults.standard.set(oldAudio, forKey: "playback.audioLanguage"); UserDefaults.standard.set(oldSubs, forKey: "playback.subtitleLanguage") }
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "LanguageDefaults", withExtension: "mp4"))
        let player = AVPlayer()
        PlaybackTestClock.configure(player)
        player.replaceCurrentItem(with: AVPlayerItem(url: url))
        let tracks = PlaybackTracks()
        defer { tracks.detach(); player.replaceCurrentItem(with: nil) }
        await tracks.attach(player: player, episodeID: "fixture:languages", subtitles: [], releaseKey: "release-a")
        let selected = try XCTUnwrap(tracks.audio.first { $0.displayName == tracks.selectedAudio })
        XCTAssertTrue(PlaybackTracks.matches(selected, language: "ja"))
        XCTAssertEqual(tracks.selectedAudioIndex, 1, "The file defaults to English; Japanese must be explicitly selected")
        let english = try XCTUnwrap(tracks.audio.first { PlaybackTracks.matches($0, language: "en") })
        tracks.selectAudio(english)
        tracks.off()
        tracks.addOnlineSubtitles([.init(id: "arabic", url: URL(string: "https://subs.example/ar.srt")!, lang: "ara")])
        XCTAssertEqual(tracks.selectedSubtitle, "off")
        XCTAssertEqual(tracks.selectedAudio, english.displayName)
        XCTAssertEqual(tracks.external.count, 1)
    }
    @MainActor func testArabicSubtitleFallbackRendersAndCachesPerRelease() async throws {
        try AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try AVAudioSession.sharedInstance().setActive(true)
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [BrowsingFixture.self]
        let tracks = PlaybackTracks(subtitleSession: URLSession(configuration: config))
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Tracks", withExtension: "mp4"))
        let player = AVPlayer()
        PlaybackTestClock.configure(player)
        player.replaceCurrentItem(with: AVPlayerItem(url: url))
        let id = "fixture:arabic-\(UUID())"
        defer { tracks.detach(); player.pause(); player.replaceCurrentItem(with: nil); try? FileManager.default.removeItem(at: SubtitleCache.location(id)) }
        await tracks.attach(player: player, episodeID: id, subtitles: [], releaseKey: "release-a")
        tracks.addOnlineSubtitles([.init(id: "ar", url: URL(string: "https://subs.example/ar.srt")!, lang: "ara", name: "Matching release")])
        player.play()
        for _ in 0..<70 { if tracks.text.contains("ترجمة") { break }; try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertGreaterThan(player.currentTime().seconds, 0.5, "status=\(player.currentItem?.status.rawValue ?? -1), error=\((player.currentItem?.error as NSError?)?.code ?? 0)")
        XCTAssertTrue(tracks.text.contains("ترجمة"))
        XCTAssertEqual(SubtitleCache.load(id).first?.releaseKey, "release-a")
        XCTAssertEqual(SubtitleCache.load(id).first?.name, "Matching release")
        tracks.detach()
        await tracks.attach(player: player, episodeID: id, subtitles: [], releaseKey: "release-b")
        XCTAssertTrue(tracks.cached.isEmpty, "Subtitles from a different release must not be automatically reused")
    }

    @MainActor func testMatroskaDefaultsToJapaneseAndArabicInSharedOverlay() async throws {
        try AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try AVAudioSession.sharedInstance().setActive(true)
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "LanguageDefaults", withExtension: "mkv"))
        let remux = try await MatroskaPlayback.prepare(url)
        let player = AVPlayer()
        PlaybackTestClock.configure(player)
        player.replaceCurrentItem(with: AVPlayerItem(asset: remux.asset))
        let tracks = PlaybackTracks()
        defer { tracks.detach(); player.pause(); player.replaceCurrentItem(with: nil); withExtendedLifetime(remux) {} }
        await tracks.attach(player: player, episodeID: "fixture:embedded-arabic", subtitles: [])
        XCTAssertEqual(tracks.selectedAudioIndex, 1)
        XCTAssertFalse(tracks.needsSubtitleLookup, "Embedded Arabic must avoid an unnecessary online lookup")
        player.play()
        for _ in 0..<70 { if tracks.text.contains("ترجمة") { break }; try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertGreaterThan(player.currentTime().seconds, 0.5, "status=\(player.currentItem?.status.rawValue ?? -1), error=\((player.currentItem?.error as NSError?)?.code ?? 0)")
        XCTAssertTrue(tracks.text.contains("ترجمة"))
    }

}

final class DiscoveryRequestTests: XCTestCase {
    private func api() -> CatalogAPI {
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [BrowsingFixture.self]
        return CatalogAPI(session: URLSession(configuration: config))
    }
    override func setUp() { BrowsingFixture.reset() }

    @MainActor func testCancellationIsNotReportedAsFailureAndNextSearchSucceeds() async {
        let search = DiscoverSearch(); let api = api()
        BrowsingFixture.cancelNext = true
        await search.search("blac", api: api, debounce: false)
        XCTAssertNil(search.error)
        await search.search("black", api: api, debounce: false)
        XCTAssertNil(search.error); XCTAssertFalse(search.loading)
        XCTAssertEqual(search.items.first?.name, "Black Clover")
        XCTAssertEqual(BrowsingFixture.sort, ["SEARCH_MATCH"])
    }
    @MainActor func testOutOfOrderSearchCannotReplaceCurrentResults() async throws {
        let search = DiscoverSearch(); let api = api()
        BrowsingFixture.delayOld = true
        let old = Task { await search.search("old", api: api, debounce: false) }
        try await Task.sleep(for: .milliseconds(30))
        await search.search("black", api: api, debounce: false)
        await old.value
        XCTAssertEqual(search.items.first?.name, "Black Clover")
    }
    func testTransientReadRetriesAndSubtitleLookupFiltersArabic() async throws {
        BrowsingFixture.failNext = true
        let result = try await api().discover(page: 1, search: "black")
        XCTAssertEqual(result.items.first?.id, "97940")
        XCTAssertEqual(BrowsingFixture.graphRequests, 2)
        let client = api()
        let rows = try await client.subtitleSources(epID: "anilist:97940:52", source: nil,
            manifest: URL(string: "https://addon.example/manifest.json")!, language: "ar")
        XCTAssertEqual(rows.count, 1); XCTAssertEqual(rows.first?.lang, "ara")
        XCTAssertEqual(BrowsingFixture.subtitlePath, "/subtitles/series/tt7441658:1:52.json")
    }
    func testEpisodeGuidePaginationPreservesUnknownFlags() async throws {
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [BrowsingFixture.self]
        let guide = EpisodeGuide(session: URLSession(configuration: config), directory: nil)
        let rows = try await guide.classifications(malID: 999999, refresh: true)
        XCTAssertEqual(rows[1]?.filler, false); XCTAssertEqual(rows[101]?.filler, true)
        XCTAssertNil(rows[2]); XCTAssertEqual(BrowsingFixture.guidePages, [1, 2])
    }
}

private final class BrowsingFixture: URLProtocol {
    static var cancelNext = false, failNext = false, delayOld = false
    static var graphRequests = 0
    static var sort: [String] = []
    static var guidePages: [Int] = []
    static var subtitlePath = ""
    static func reset() { cancelNext = false; failNext = false; delayOld = false; graphRequests = 0; sort = []; guidePages = []; subtitlePath = "" }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!
        var body = "", status = 200, delay = 0.0
        switch url.host {
        case "graphql.anilist.co":
            Self.graphRequests += 1
            if Self.cancelNext { Self.cancelNext = false; client?.urlProtocol(self, didFailWithError: URLError(.cancelled)); return }
            let payload = Self.body(request)
            let variables = payload["variables"] as? [String: Any] ?? [:]
            Self.sort = variables["sort"] as? [String] ?? []
            if Self.failNext { Self.failNext = false; status = 503; body = "{}" }
            else {
                let old = variables["search"] as? String == "old"
                delay = old && Self.delayOld ? 0.2 : 0
                body = "{\"data\":{\"Page\":{\"pageInfo\":{\"hasNextPage\":false},\"media\":[{\"id\":\(old ? 1 : 97940),\"title\":{\"english\":\"\(old ? "Old result" : "Black Clover")\"}}]}}}"
            }
        case "api.ani.zip": body = #"{"mappings":{"anilist_id":97940,"kitsu_id":13209}}"#
        case "anime-kitsu.strem.fun": body = #"{"meta":{"id":"kitsu:13209","imdb_id":"tt7441658","videos":[{"id":"kitsu:13209:52","imdbSeason":1,"imdbEpisode":52}]}}"#
        case "subs.example": body = "1\n00:00:00,500 --> 00:00:05,500\nترجمة عربية للتجربة\n"
        case "api.jikan.moe":
            let page = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "page" }?.value.flatMap(Int.init) ?? 1
            Self.guidePages.append(page)
            body = page == 1 ? #"{"pagination":{"has_next_page":true},"data":[{"mal_id":1,"filler":false,"recap":false},{"mal_id":2}]}"# : #"{"pagination":{"has_next_page":false},"data":[{"mal_id":101,"filler":true,"recap":false}]}"#
        default:
            if url.lastPathComponent == "manifest.json" { body = #"{"resources":["subtitles"],"types":["series"],"idPrefixes":["tt"]}"# }
            else {
                Self.subtitlePath = url.path
                body = #"{"subtitles":[{"id":"ar","url":"https://subs.example/ar.srt","lang":"ara","movieReleaseName":"Release A"},{"id":"en","url":"https://subs.example/en.srt","lang":"eng"}]}"#
            }
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: ["Retry-After":"0"])!
        let data = Data(body.utf8)
        let deliver = { [self] in client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed); client?.urlProtocol(self, didLoad: data); client?.urlProtocolDidFinishLoading(self) }
        if delay > 0 { DispatchQueue.global().asyncAfter(deadline: .now() + delay, execute: deliver) } else { deliver() }
    }
    override func stopLoading() {}
    static func body(_ request: URLRequest) -> [String: Any] {
        var data = request.httpBody
        if data == nil, let stream = request.httpBodyStream {
            stream.open(); defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 4096), value = Data()
            while stream.hasBytesAvailable { let n = stream.read(&buffer, maxLength: buffer.count); if n <= 0 { break }; value.append(buffer, count: n) }
            data = value
        }
        return data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
    }
}
