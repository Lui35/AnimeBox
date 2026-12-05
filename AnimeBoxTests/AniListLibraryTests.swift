import XCTest
@testable import AnimeBox

final class AniListLibraryTests: XCTestCase {
    func testAllStatusesRemainDistinctAndOldRawValuesSurvive() {
        XCTAssertEqual(LibraryCategory.watched.rawValue, "1")
        for status in AniListStatus.allCases {
            XCTAssertEqual(status.libraryCategory?.aniListStatus, status)
        }
    }

    @MainActor func testFavoriteAndStatusAreIndependentAcrossRemoteUpdates() {
        let name = "AnimeBoxTests.entries.\(UUID())"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let store = LibraryStore(defaults: defaults)
        let anime = Anime(id: "21", name: "One Piece")
        store.toggleFavorite(anime)
        store.mergeAniListCategories([(anime, .paused)], replaceExisting: true)
        XCTAssertTrue(store.isFavorite(anime))
        XCTAssertEqual(store.category(for: anime), .paused)
        store.mergeRemoteFavorites([], preserving: [], replace: true)
        XCTAssertFalse(store.isFavorite(anime))
        XCTAssertEqual(store.category(for: anime), .paused)
        store.toggleFavorite(anime)
        store.setCategory(.dropped, for: anime)
        XCTAssertTrue(store.isFavorite(anime))
        XCTAssertEqual(store.category(for: anime), .dropped)
        let restored = LibraryStore(defaults: defaults)
        XCTAssertTrue(restored.isFavorite(anime))
        XCTAssertEqual(restored.category(for: anime), .dropped)
    }

    @MainActor func testDetailsPersistAndExplicitProgressCanDecrease() {
        let name = "AnimeBoxTests.details.\(UUID())"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let store = LibraryStore(defaults: defaults)
        let anime = Anime(id: "21", name: "One Piece")
        var details = ListEntryDetails()
        details.score = 85; details.notes = "Continue Saturday"; details.repeatCount = 2
        details.customLists = [" Weekend ", "Weekend", ""]
        store.updateDetails(details, for: anime)
        store.setProgress(6, for: anime)
        store.setProgress(2, for: anime)
        XCTAssertEqual(store.highestWatchedEpisode(forAnimeID: anime.id), 2)
        XCTAssertFalse(store.isSeen(Episode(id: "anilist:21:3", name: "Episode 3")))
        let restored = LibraryStore(defaults: defaults)
        XCTAssertEqual(restored.entryDetails[anime.id]?.notes, details.notes)
        restored.mergeCustomListNames(["Empty remote list"])
        XCTAssertEqual(restored.customListNames, ["Empty remote list", "Weekend"])
        XCTAssertEqual(restored.entryDetails[anime.id]?.score, 85)
        let baseline = AniListLocalState.capture(restored)
        restored.recordOpened(anime)
        XCTAssertTrue(AniListLocalState.changed(AniListLocalState.capture(restored), from: baseline).isEmpty)
        restored.setCategory(.rewatching, for: anime)
        XCTAssertEqual(restored.highestWatchedEpisode(forAnimeID: anime.id), 0)
        XCTAssertEqual(AniListLocalState.capture(restored)[anime.id]?.status, .repeating)
        restored.setCategory(nil, for: anime)
        XCTAssertNil(AniListLocalState.capture(restored)[anime.id], "A local shelf removal must not upload Watching from retained episode history")
    }

    func testSortingKeepsUnscoredLastAndFiltersCombine() {
        var a = Anime(id: "1", name: "A"); a.format = "TV"; a.genres = ["Drama"]; a.year = "2024"
        let b = Anime(id: "2", name: "B")
        var d = ListEntryDetails(); d.score = 80
        for descending in [true, false] {
            XCTAssertEqual(LibrarySort.score.sorted([b, a], details: [a.id: d], categories: [:], progress: [:], descending: descending).map(\.id), [a.id, b.id])
        }
        var filters = LibraryFilters(); filters.format = "TV"; filters.genre = "Drama"; filters.minimumScore = 70
        XCTAssertTrue(filters.includes(a, details: d)); XCTAssertFalse(filters.includes(b, details: d))
    }

    func testFuzzyDatesClearWithNullAndCustomListShapesDecode() throws {
        let data = try JSONSerialization.data(withJSONObject: ListDate().variables)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertTrue(object["year"] is NSNull)
        let labels = try JSONDecoder().decode(ListLabels.self, from: Data(#"{"Weekend":true,"Old":false}"#.utf8))
        XCTAssertEqual(labels.names, ["Weekend"])
    }

    func testPlaybackSourceRankingPrefersCompatibleAudioWithoutDiscardingChoices() throws {
        let json = #"{"streams":[{"url":"https://example.org/a.mkv","title":"Opus"},{"url":"https://example.org/b","behaviorHints":{"filename":"release.AAC.mkv"}},{"url":"https://example.org/c.mp4"}]}"#
        let rows = try AIOStreamsClient.decode(Data(json.utf8))
        XCTAssertEqual(rows.map { $0.url.lastPathComponent }, ["c.mp4", "b", "a.mkv"])
        XCTAssertTrue(rows[1].isMatroska); XCTAssertTrue(rows[1].isPCCompatible)
    }
}

final class AniListMutationTests: XCTestCase {
    func testSendsOnlyChangedFieldsAndClearsDates() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [AniListMutationFixture.self]
        let client = AniListClient(session: URLSession(configuration: configuration))
        var details = ListEntryDetails(); details.score = 70; details.startedAt = ListDate(year: 2024, month: 2)
        let previous = AniListLocalState(status: .paused, progress: 3, details: details)
        details.notes = "New note"; details.score = 90; details.startedAt = .init()
        let current = AniListLocalState(status: .paused, progress: 0, details: details)
        try await client.saveEntry(mediaID: 21, current: current, previous: previous, token: "fixture")
        let values = try XCTUnwrap(AniListMutationFixture.variables)
        XCTAssertEqual(Set(values.keys), ["mediaId", "progress", "scoreRaw", "notes", "startedAt"])
        XCTAssertEqual(values["progress"] as? Int, 0)
        XCTAssertEqual(values["scoreRaw"] as? Int, 90)
        XCTAssertTrue((values["startedAt"] as? [String: Any])?["year"] is NSNull)
        AniListMutationFixture.variables = nil
        try await client.saveEntry(mediaID: 21, current: current, previous: current, token: "fixture")
        XCTAssertNil(AniListMutationFixture.variables, "An unchanged entry must not write to AniList")
        try await client.saveEntry(mediaID: 21, current: .init(status: nil, progress: nil, isFavorite: false), previous: current, token: "fixture")
        XCTAssertNil(AniListMutationFixture.variables, "Removing a favorite must not clear remote list metadata")
    }
}
private final class AniListMutationFixture: URLProtocol {
    static var variables: [String: Any]?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        var data = request.httpBody
        if data == nil, let stream = request.httpBodyStream {
            stream.open(); defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 4096); var body = Data()
            while stream.hasBytesAvailable { let count = stream.read(&buffer, maxLength: buffer.count); if count <= 0 { break }; body.append(buffer, count: count) }
            data = body
        }
        if let data, let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any] { Self.variables = body["variables"] as? [String: Any] }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{"data":{"SaveMediaListEntry":{"id":1}}}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
