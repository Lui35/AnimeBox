import AVFoundation
import XCTest
@testable import AnimeBox

final class AddonPreviewTests: XCTestCase {
    func testLegacyPreferencesMigrateWithoutStoringManifestInDefaults() throws {
        let name = "addon-test-\(UUID())", defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(false, forKey: "playback.subtitleAddonEnabled")
        let values = AddonConfiguration.snapshot(defaults: defaults, legacyManifest: "https://custom.example/private-token/manifest.json")
        XCTAssertEqual(values.count, 6)
        XCTAssertFalse(values.first { $0.id == AddonConfiguration.metadataID }!.enabled)
        XCTAssertTrue(values.contains { $0.id == AddonConfiguration.subSenseID })
        XCTAssertTrue(values.contains { $0.id == AddonConfiguration.openSubtitlesPlusID })
        XCTAssertTrue(values.filter { $0.kind == .subtitles }.allSatisfy { !$0.enabled })
        XCTAssertTrue(values.first { $0.id == AddonConfiguration.importedID }!.customManifest)
        let encoded = try JSONEncoder().encode(values)
        XCTAssertFalse(String(decoding: encoded, as: UTF8.self).contains("private-token"))
        XCTAssertFalse(String(decoding: encoded, as: UTF8.self).contains("https://"))
    }
    @MainActor func testAddonEnableStateAndCustomConfigurationPersistSeparately() throws {
        let name = "addon-test-\(UUID())", defaults = UserDefaults(suiteName: name)!
        let id = "test-" + UUID().uuidString
        defer { defaults.removePersistentDomain(forName: name); AddonSecrets.delete(id) }
        var secrets: [String: String] = [:]
        let store = AddonStore(defaults: defaults, legacyManifest: nil,
            saveSecret: { secrets[$1] = $0 }, deleteSecret: { secrets.removeValue(forKey: $0) })
        store.setEnabled(AddonConfiguration.subSenseID, false)
        let item = InstalledAddon(id: id, name: "My captions", kind: .subtitles, enabled: true)
        try store.save(item, manifest: "https://sub.example/private-token/manifest.json")
        let loaded = AddonConfiguration.snapshot(defaults: defaults, legacyManifest: nil)
        XCTAssertFalse(loaded.first { $0.id == AddonConfiguration.subSenseID }!.enabled)
        XCTAssertEqual(secrets[id], "https://sub.example/private-token/manifest.json")
        XCTAssertFalse(String(decoding: defaults.data(forKey: AddonConfiguration.storageKey)!, as: UTF8.self).contains("private-token"))
        store.remove(AddonConfiguration.openSubtitlesID)
        XCTAssertTrue(store.installed.contains { $0.id == AddonConfiguration.openSubtitlesID })
        store.remove(id); XCTAssertNil(secrets[id])
        XCTAssertFalse(store.installed.contains { $0.id == id })
    }
    func testDisabledProvidersMakeNoMetadataOrStreamRequests() async throws {
        let defaults = UserDefaults.standard, original = defaults.object(forKey: AddonConfiguration.storageKey)
        defer { if let original { defaults.set(original, forKey: AddonConfiguration.storageKey) } else { defaults.removeObject(forKey: AddonConfiguration.storageKey) } }
        var values = AddonConfiguration.builtIns
        for index in values.indices { values[index].enabled = false }
        defaults.set(try JSONEncoder().encode(values), forKey: AddonConfiguration.storageKey)
        let recorder = ProviderRecorder(), api = api(recorder: recorder)
        let tracks = try await api.subtitleSources(epID: "anilist:97940:50", source: nil)
        XCTAssertTrue(tracks.isEmpty)
        do { _ = try await api.playbackSources(epID: "anilist:97940:50"); XCTFail("Disabled AIO must not resolve streams") }
        catch { XCTAssertTrue(error.localizedDescription.contains("disabled")) }
        XCTAssertEqual(recorder.requests, 0)
    }
    func testProvidersDeliverProgressIsolateFailureAndAttributeResults() async throws {
        let recorder = ProviderRecorder(), api = api(recorder: recorder)
        let providers = ["fast", "slow", "failed"].map { SubtitleProvider(id: $0, name: $0.capitalized, manifest: URL(string: "https://\($0).example/manifest.json")!) }
        let rows = try await api.subtitleSearch(epID: "anilist:97940:50", source: nil, language: "ar", providers: providers) { value in recorder.receive(value) }
        XCTAssertEqual(rows.map(\.providerName), ["Fast", "Slow"])
        XCTAssertEqual(rows.map(\.providerID), ["fast", "slow"])
        XCTAssertTrue(recorder.events.firstIndex(of: "fast")! < recorder.events.firstIndex(of: "slow")!)
        XCTAssertTrue(recorder.failed.contains("failed"))
        XCTAssertEqual(rows.count, 2)
    }
    func testUnsupportedFileRangesAreAttemptedOnceAcrossProviders() async throws {
        let recorder = ProviderRecorder(), api = api(recorder: recorder)
        let providers = ["fast", "slow"].map { SubtitleProvider(id: $0, name: $0, manifest: URL(string: "https://\($0).example/manifest.json")!) }
        let source = StreamCandidate(url: URL(string: "https://media.example/video.mkv")!, title: "", subtitles: [], headers: [:], filename: "Show E50.mkv")
        let rows = try await api.subtitleSearch(epID: "anilist:97940:50", source: source, language: "ar", providers: providers)
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(recorder.mediaRequests, 1, "Unsupported ranges must fall back once, without each provider repeating the video request")
    }
    func testDualIdentifierProvidersUseVerifiedIMDbAndDecodeReleaseAliases() async throws {
        let recorder = ProviderRecorder(), api = api(recorder: recorder)
        let providers = [SubtitleProvider(id: "plus", name: "OpenSubtitles v3+", manifest: URL(string: "https://aliases.example/manifest.json")!)]
        let rows = try await api.subtitleSearch(epID: "anilist:97940:50", source: nil, language: "ar", providers: providers)
        XCTAssertEqual(rows.map(\.name), ["Black Clover E50", "[HorribleSubs] Black Clover - 50 [1080p]"])
        XCTAssertEqual(rows.map(\.providerName), ["OpenSubtitles v3+", "OpenSubtitles v3+"])
        XCTAssertEqual(rows.map(\.match), [.unverified, .unverified])
    }
    func testExplicitEpisodeConflictsAreRejectedWithoutGuessingUnknownNames() {
        for title in ["Black Clover E50.srt", "[HorribleSubs] Black Clover - 50 [1080p].ass", "Show S01E50", "Show Season 1 Episode 50"] {
            XCTAssertTrue(SubtitleAddons.matchesEpisode(title, absolute: 50, season: 1, episode: 50), title)
        }
        for title in ["[Crunchyroll] Black Clover - 150", "Show E150", "Show S01E150", "Show Season 2 Episode 50"] {
            XCTAssertFalse(SubtitleAddons.matchesEpisode(title, absolute: 50, season: 1, episode: 50), title)
        }
        XCTAssertTrue(SubtitleAddons.matchesEpisode("Unknown edit 1080p 2020", absolute: 50, season: 1, episode: 50))
        XCTAssertTrue(SubtitleAddons.matchesEpisode("Show - 50", absolute: 50, season: 2, episode: 2))
        XCTAssertTrue(SubtitleAddons.matchesEpisode("Show S02E02", absolute: 50, season: 2, episode: 2))
    }
    @MainActor func testLookupFailureFinishesProviderStatus() {
        let tracks = PlaybackTracks()
        let providers = [SubtitleProvider(id: "a", name: "Provider", manifest: URL(string: "https://a.example/manifest.json")!)]
        tracks.beginSubtitleSearch(providers)
        XCTAssertTrue(tracks.isFindingSubtitles)
        tracks.failSubtitleSearch()
        XCTAssertFalse(tracks.isFindingSubtitles)
        XCTAssertEqual(tracks.providerStatuses.first?.label, "Unavailable")
        XCTAssertNotNil(tracks.subtitleStatus)
    }
    func testPlacementUsesPictureBoundsAndClampsTextInsideThem() {
        let portrait = SubtitlePlacement.videoRect(container: CGSize(width: 400, height: 700), video: CGSize(width: 1920, height: 1080), fills: false)
        XCTAssertEqual(portrait.width, 400); XCTAssertEqual(portrait.height, 225)
        XCTAssertEqual(portrait.minY, 237.5)
        let bottom = SubtitlePlacement.centerY(fraction: 0.95, rect: portrait, textHeight: 40)
        XCTAssertLessThanOrEqual(bottom + 20, portrait.maxY)
        XCTAssertGreaterThanOrEqual(SubtitlePlacement.centerY(fraction: 0, rect: portrait, textHeight: 40) - 20, portrait.minY)
        let fill = SubtitlePlacement.videoRect(container: CGSize(width: 500, height: 300), video: CGSize(width: 1920, height: 1080), fills: true)
        XCTAssertEqual(fill, CGRect(x: 0, y: 0, width: 500, height: 300))
        XCTAssertEqual(SubtitlePlacement.videoRect(container: .zero, video: .zero, fills: false), .zero)
    }
    @MainActor func testManualSubtitleChoiceRestoresForSameReleaseOnly() async throws {
        let id = "fixture:choice-" + UUID().uuidString
        defer { UserDefaults.standard.removeObject(forKey: SubtitleTimingStore.selectionKey(episode: id, release: "a")) }
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Tracks", withExtension: "mp4"))
        let player = try await openFixturePlayback(url), tracks = PlaybackTracks()
        defer { tracks.detach(); player.close(); try? FileManager.default.removeItem(at: SubtitleCache.location(id)) }
        let a = CachedSubtitle(id: "ar-a", language: "ar", cues: [.init(start: 0, end: 20, text: "أ")], releaseKey: "a")
        let b = CachedSubtitle(id: "ar-b", language: "ar", cues: [.init(start: 0, end: 20, text: "ب")], releaseKey: "a")
        let file = SubtitleCache.location(id)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode([a, b]).write(to: file)
        tracks.attach(player: player, episodeID: id, subtitles: [], releaseKey: "a")
        tracks.selectCached(b)
        tracks.attach(player: player, episodeID: id, subtitles: [], releaseKey: "a")
        XCTAssertEqual(tracks.selectedSubtitle, "ar-b")
        tracks.attach(player: player, episodeID: id, subtitles: [], releaseKey: "b")
        XCTAssertEqual(tracks.selectedSubtitle, "off")
    }
    private func api(recorder: ProviderRecorder) -> CatalogAPI {
        ProviderFixture.recorder = recorder
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [ProviderFixture.self]
        return CatalogAPI(session: URLSession(configuration: config))
    }
}

private final class ProviderRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var _events: [String] = [], _failed: [String] = []
    private var _requests = 0, _mediaRequests = 0
    var events: [String] { lock.lock(); defer { lock.unlock() }; return _events }
    var failed: [String] { lock.lock(); defer { lock.unlock() }; return _failed }
    var requests: Int { lock.lock(); defer { lock.unlock() }; return _requests }
    var mediaRequests: Int { lock.lock(); defer { lock.unlock() }; return _mediaRequests }
    func request(isMedia: Bool) { lock.lock(); _requests += 1; if isMedia { _mediaRequests += 1 }; lock.unlock() }
    func receive(_ value: SubtitleProviderResult) { lock.lock(); _events.append(value.id); if value.failed { _failed.append(value.id) }; lock.unlock() }
}
private final class ProviderFixture: URLProtocol {
    static var recorder: ProviderRecorder?
    private var pending: DispatchWorkItem?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.recorder?.request(isMedia: request.url?.host == "media.example")
        let url = request.url!, host = url.host!
        let text: String, status: Int
        if host == "media.example" { status = 200; text = "{}" }
        else if host == "api.ani.zip" { status = 200; text = #"{"mappings":{"anilist_id":97940,"kitsu_id":13209}}"# }
        else if host == "anime-kitsu.strem.fun" {
            status = 200; text = #"{"meta":{"id":"kitsu:13209","imdb_id":"tt7441658","videos":[{"id":"kitsu:13209:50","imdbSeason":1,"imdbEpisode":50}]}}"#
        }
        else if host == "aliases.example" {
            status = 200
            if url.lastPathComponent == "manifest.json" { text = #"{"resources":["subtitles"],"types":["series"],"idPrefixes":["tt","kitsu"]}"# }
            else {
                XCTAssertTrue(url.path.contains("tt7441658:1:50"), url.path)
                text = #"{"subtitles":[{"id":1,"url":"https://subs.example/a.vtt","lang_code":"ar","title":"Black Clover E50","moviehash":null},{"id":"b","url":"https://subs.example/b.srt","lang":"ara","releaseName":"[HorribleSubs] Black Clover - 50 [1080p]","fileName":"Black Clover E50.srt"},{"id":"c","url":"https://subs.example/c.vtt","lang":"ara","title":"[Zero-Kon] Black Clover - 150 [WEB]"}]}"#
            }
        }
        else if host == "failed.example" { status = 404; text = "{}" }
        else if url.lastPathComponent == "manifest.json" { status = 200; text = #"{"resources":["subtitles"],"types":["series"],"idPrefixes":["kitsu:"]}"# }
        else {
            XCTAssertTrue(url.path.contains("kitsu:13209:50"))
            status = 200; text = "{\"subtitles\":[{\"id\":\"\(host)\",\"url\":\"https://subs.example/\(host).srt\",\"lang\":\"ara\",\"movieReleaseName\":\"Release \(host)\"}]}"
        }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
            self.client?.urlProtocol(self, didLoad: Data(text.utf8)); self.client?.urlProtocolDidFinishLoading(self)
        }
        pending = work
        if host == "slow.example", url.lastPathComponent != "manifest.json" { DispatchQueue.global().asyncAfter(deadline: .now() + 0.2, execute: work) }
        else { work.perform() }
    }
    override func stopLoading() { pending?.cancel() }
}
