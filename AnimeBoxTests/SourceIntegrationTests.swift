import XCTest
@testable import AnimeBox

final class SourceIntegrationTests: XCTestCase {
    func testEpisodeIdentitySurvivesTitlesAndSourceChanges() throws {
        let key = try XCTUnwrap(EpisodeKey("anilist:16498:2"))
        XCTAssertEqual(key.mediaID, 16498); XCTAssertEqual(key.number, 2)
        XCTAssertNil(EpisodeKey("mal:16498:2")); XCTAssertNil(EpisodeKey("anilist:0:1"))
        XCTAssertNil(EpisodeKey("anilist:21:-1")); XCTAssertNil(EpisodeKey("anilist:21:1:2"))
        let episode = Episode(id: key.description, name: "Episode 2 · The year 2000")
        XCTAssertEqual(episode.episodeNumber, 2)
        XCTAssertEqual(episode.episodeTypeLabel, "Episode")
    }
    func testMappingUsesVerifiedSeriesAndExplicitEpisodeNumber() throws {
        let json = #"{"mappings":{"anilist_id":16498,"kitsu_id":7442,"mal_id":16498},"episodes":{"1":{"airDate":"2013-04-07","title":{"en":"First"}},"S1":{"airDate":"2013-04-08"},"2":{"airDate":"2999-01-01"}}}"#
        let mapping = try JSONDecoder().decode(EpisodeMetadata.self, from: Data(json.utf8))
        XCTAssertEqual(mapping.streamID(episode: 3), "kitsu:7442:3")
        XCTAssertEqual(mapping.releasedEpisodeCount(now: Date()), 1)
        XCTAssertNil(mapping.streamID(episode: 0))
    }
    func testManifestRoutingPreservesPrivateConfigurationAndRejectsUnsafeInput() throws {
        let manifest = try AIOStreamsClient.manifestURL("stremio://addon.example/private/config/manifest.json")
        let url = try AIOStreamsClient.streamURL(manifest: manifest, videoID: "kitsu:7442:1")
        XCTAssertEqual(url.absoluteString, "https://addon.example/private/config/stream/series/kitsu:7442:1.json")
        for input in ["http://addon.example/manifest.json", "https://user:pass@addon.example/manifest.json", "https://addon.example/configure"] {
            XCTAssertThrowsError(try AIOStreamsClient.manifestURL(input))
        }
        XCTAssertThrowsError(try AIOStreamsClient.streamURL(manifest: manifest, videoID: "../../bad"))
    }
    func testAIOStreamsAcceptsDirectHTTPSAndTracksWithoutTorrentFallback() throws {
        let data = Data(#"{"streams":[{"infoHash":"abc"},{"url":"http://bad.example/a.mp4"},{"url":"https://cdn.example/video.mp4","name":"TorBox 1080p","subtitles":[{"id":"en","url":"https://cdn.example/en.vtt","lang":"eng"}],"behaviorHints":{"proxyHeaders":{"request":{"Referer":"https://example.com"}}}},{"url":"https://cdn.example/video.mp4"}]}"#.utf8)
        let sources = try AIOStreamsClient.decode(data)
        XCTAssertEqual(sources.count, 1); XCTAssertEqual(sources[0].subtitles.first?.lang, "eng")
        XCTAssertEqual(sources[0].headers["Referer"], "https://example.com")
        XCTAssertFalse(sources[0].isPCCompatible)
        XCTAssertThrowsError(try AIOStreamsClient.decode(Data(#"{"streams":[{"infoHash":"abc"}]}"#.utf8)))
    }
    func testKnownPlayableFormatsRankAheadOfOpaquePackLinks() throws {
        let data = Data(#"{"streams":[{"url":"https://cdn.example/opaque","name":"Pack"},{"url":"https://cdn.example/file","behaviorHints":{"filename":"Show S01E52 H.264 DDP2.0.mkv"}}]}"#.utf8)
        let candidates = try AIOStreamsClient.decode(data)
        XCTAssertEqual(candidates.first?.filename, "Show S01E52 H.264 DDP2.0.mkv")
    }

    func testVTTAndSRTSeekAndOverlapTiming() throws {
        let vtt = "WEBVTT\n\n00:00:01.000 --> 00:00:03.000 align:center\n<i>Hello</i>\n\nsecond\n00:00:02.000 --> 00:00:04.000\nWorld\n"
        let cues = try TimedSubtitles.parse(vtt)
        XCTAssertEqual(TimedSubtitles.text(at: 0, cues: cues), "")
        XCTAssertEqual(TimedSubtitles.text(at: 2.5, cues: cues), "Hello\nWorld")
        XCTAssertEqual(TimedSubtitles.text(at: 3, cues: cues), "World")
        XCTAssertEqual(TimedSubtitles.text(at: 1.5, cues: cues), "Hello", "Seeking backwards must restore prior cues")
        XCTAssertEqual(TimedSubtitles.text(at: 4, cues: cues), "")
        let srt = try TimedSubtitles.parse("1\r\n00:01:02,500 --> 00:01:04,000\r\nTest\r\n")
        XCTAssertEqual(srt.first?.start, 62.5)
        XCTAssertThrowsError(try TimedSubtitles.parse("[Script Info]\nASS is not WebVTT"))
    }
    func testNullTranslationPreservesConanEpisodeArtworkAndNumbering() throws {
        let json = #"{"mappings":{"anilist_id":235,"mal_id":235},"episodes":{"1":{"title":{"en":"The Roller Coaster Murder Case","ja":null},"image":"https://artworks.example/conan.jpg","airDate":"1996-01-08","seasonNumber":1,"episodeNumber":1}}}"#
        let metadata = try JSONDecoder().decode(EpisodeMetadata.self, from: Data(json.utf8))
        let media = try JSONDecoder().decode(CatalogMedia.self, from: Data(#"{"id":235,"title":{"romaji":"Detective Conan"},"status":"RELEASING"}"#.utf8))
        let episode = try XCTUnwrap(CatalogAPI.episodes(media: media, metadata: metadata).first)
        XCTAssertEqual(episode.imageURL?.absoluteString, "https://artworks.example/conan.jpg")
        XCTAssertEqual(episode.episodeNumber, 1)
        XCTAssertEqual(FillerFallbacks.entries(malID: 235)[6]?.filler, true)
        XCTAssertFalse(SubtitleAddons.matchesEpisode("Black Clover_S01E17_Il distruttore.mp4", absolute: 52, season: 1, episode: 52, allowOtherSeasons: true))
        XCTAssertTrue(SubtitleAddons.matchesEpisode("Black Clover S01E052 AAC.mkv", absolute: 52, season: 1, episode: 52, allowOtherSeasons: true))
    }
    func testAiredEpisodeInventoryOmitsFutureEpisodesAndKeepsDescendingOrder() throws {
        let json = #"{"id":21,"title":{"romaji":"One Piece"},"episodes":null,"status":"RELEASING","nextAiringEpisode":{"episode":4,"airingAt":2000000000}}"#
        let media = try JSONDecoder().decode(CatalogMedia.self, from: Data(json.utf8))
        let episodes = CatalogAPI.episodes(media: media, metadata: nil)
        XCTAssertEqual(episodes.map(\.id), ["anilist:21:3", "anilist:21:2", "anilist:21:1"])
    }
}

final class TrackingTransferTests: XCTestCase {
    @MainActor
    func testImportedShelfKeepsLocalRemovalsAndPendingChoices() throws {
        let name = "AnimeBoxTests.tracking.\(UUID())"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let library = LibraryStore(defaults: defaults)
        let a = Anime(id: "21", name: "One Piece")
        library.setCategory(.watchingNow, for: a)
        library.mergeAniListCategories([(a, .watched)], replaceExisting: true, preserving: [a.id])
        XCTAssertEqual(library.category(for: a), .watchingNow)
        library.mergeAniListCategories([(a, .watched)], replaceExisting: true)
        XCTAssertEqual(library.category(for: a), .watched)
        library.setCategory(nil, for: a)
        library.mergeAniListCategories([(a, .watchLater)], replaceExisting: true)
        XCTAssertNil(library.category(for: a), "A remote pull must not resurrect an explicitly removed local shelf item")
    }
    @MainActor
    func testTrackingSnapshotIgnoresBrowsingAndDetectsUnwatchToZero() throws {
        let name = "AnimeBoxTests.tracking.\(UUID())"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let library = LibraryStore(defaults: defaults)
        let a = Anime(id: "21", name: "One Piece")
        let e = Episode(id: "anilist:21:1", name: "Episode 1")
        library.setCategory(.watchingNow, for: a); library.markSeen(e, anime: a)
        let baseline = AniListLocalState.capture(library)
        library.recordOpened(a)
        XCTAssertTrue(AniListLocalState.changed(AniListLocalState.capture(library), from: baseline).isEmpty)
        library.markUnseen(e, anime: a)
        let changes = AniListLocalState.changed(AniListLocalState.capture(library), from: baseline)
        XCTAssertEqual(changes[a.id]?.progress, 0)
        XCTAssertEqual(changes.count, 1)
    }
}

final class CatalogContractTests: XCTestCase {
    func testAniListDetailsMapThroughVerifiedEpisodeProviderToAIOStreams() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [NewBackendFixture.self]
        NewBackendFixture.mismatchedMapping = false
        NewBackendFixture.paths = []
        let api = CatalogAPI(session: URLSession(configuration: configuration), manifest: URL(string: "https://addon.example/private/manifest.json")!)
        let detail = try await api.animeDetail(id: "16498")
        XCTAssertEqual(detail.episodes.count, 2)
        XCTAssertEqual(detail.episodes.last?.name, "Episode 1 · First episode")
        XCTAssertEqual(detail.information?.studios, ["Studio"])
        let sources = try await api.playbackSources(epID: "anilist:16498:1")
        XCTAssertEqual(sources.first?.title, "TorBox fixture")
        XCTAssertTrue(NewBackendFixture.paths.contains("/private/stream/series/kitsu:7442:1.json"))
    }
    func testMismatchedSupplementalMappingFallsBackToAniListsVerifiedMALID() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [NewBackendFixture.self]
        NewBackendFixture.mismatchedMapping = true
        defer { NewBackendFixture.mismatchedMapping = false }
        NewBackendFixture.paths = []
        let api = CatalogAPI(session: URLSession(configuration: configuration), manifest: URL(string: "https://addon.example/private/manifest.json")!)
        _ = try await api.playbackSources(epID: "anilist:16498:1")
        XCTAssertTrue(NewBackendFixture.paths.contains("/private/stream/series/mal:16498:1.json"))
        XCTAssertFalse(NewBackendFixture.paths.contains { $0.contains("kitsu:7442") })
    }
}

private final class NewBackendFixture: URLProtocol {
    static var mismatchedMapping = false
    static var paths: [String] = []
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.paths.append(request.url!.path)
        let body: String
        switch request.url?.host {
        case "graphql.anilist.co":
            body = #"{"data":{"Media":{"id":16498,"idMal":16498,"title":{"english":"Attack on Titan"},"status":"FINISHED","episodes":2,"duration":24,"studios":{"nodes":[{"name":"Studio"}]}}}}"#
        case "api.ani.zip":
            body = "{\"mappings\":{\"anilist_id\":\(Self.mismatchedMapping ? 99 : 16498),\"kitsu_id\":7442},\"episodes\":{\"1\":{\"title\":{\"en\":\"First episode\"}}}}"
        default:
            body = #"{"streams":[{"url":"https://media.example/episode.mp4","name":"TorBox fixture"}]}"#
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8)); client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
