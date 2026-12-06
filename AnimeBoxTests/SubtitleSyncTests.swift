import AVFoundation
import XCTest
@testable import AnimeBox

final class SubtitleSyncTests: XCTestCase {
    func testOpenSubtitlesChecksumUsesFileSizeLittleEndianAndWraparound() throws {
        var first = Data(repeating: 0, count: 65_536), last = first
        first[0] = 1; last[7] = 1
        XCTAssertEqual(try SubtitleFileIdentity.checksum(first: first, last: last, size: 131_072).hash, "0100000000020001")
        let overflow = Data(repeating: 255, count: 65_536)
        XCTAssertEqual(try SubtitleFileIdentity.checksum(first: overflow, last: overflow, size: 131_072).hash, "000000000001c000")
        XCTAssertThrowsError(try SubtitleFileIdentity.checksum(first: first, last: last, size: 1000))
    }
    func testHashRangeValidationRejectsIgnoredRangesAndChangingFiles() {
        func response(_ code: Int, _ range: String, encoding: String = "identity") -> HTTPURLResponse {
            HTTPURLResponse(url: URL(string: "https://media.example/video.mkv")!, statusCode: code, httpVersion: nil,
                headerFields: ["Content-Range": range, "Content-Length":"65536", "Content-Encoding":encoding])!
        }
        XCTAssertEqual(SubtitleFileIdentity.validatedSize(response(206, "bytes 0-65535/200000"), start: 0, expectedSize: nil), 200000)
        XCTAssertNil(SubtitleFileIdentity.validatedSize(response(200, "bytes 0-65535/200000"), start: 0, expectedSize: nil))
        XCTAssertNil(SubtitleFileIdentity.validatedSize(response(206, "bytes 0-65535/200001"), start: 0, expectedSize: 200000))
        XCTAssertNil(SubtitleFileIdentity.validatedSize(response(206, "bytes 1-65536/200000"), start: 0, expectedSize: nil))
        XCTAssertNil(SubtitleFileIdentity.validatedSize(response(206, "bytes 0-65535/200000", encoding: "gzip"), start: 0, expectedSize: nil))
    }
    func testRemoteHashEnrichesAddonRequestAndRanksMatchEvidence() async throws {
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [SubtitleSyncFixture.self]
        let session = URLSession(configuration: config)
        let addon = SubtitleAddons(session: session)
        let source = StreamCandidate(url: URL(string: "https://media.example/private/video.mkv?token=secret")!, title: "", subtitles: [], headers: [:], filename: "Show.01.Group.mkv")
        let mapping = EpisodeMetadata(mappings: .init(anilist_id: 97940, kitsu_id: 13209), episodes: nil)
        let results = try await addon.subtitles(key: .init(mediaID: 97940, number: 1), mapping: mapping, source: source,
            manifest: URL(string: "https://addon.example/manifest.json")!, language: "all")
        XCTAssertEqual(results.map { $0.id.split(separator: ":").last.map(String.init) }, ["hash", "filename", "other"])
        XCTAssertEqual(results.map(\.match), [.hash, .filename, .unverified])
        XCTAssertEqual(results.first?.name, "Different.Name")
    }
    func testDelayDriftAndBadAnchors() throws {
        XCTAssertTrue(SubtitleMatch.releaseName("Show.01.Group", matches: "Show.01.Group.mkv"))
        XCTAssertFalse(SubtitleMatch.releaseName("Show.01.Group", matches: "Show.02.Group.mkv"))
        let later = SubtitleTiming.aligning(subtitleTime: 10, videoTime: 12)
        XCTAssertEqual(later.subtitleTime(at: 12), 10)
        let earlier = SubtitleTiming.aligning(subtitleTime: 12, videoTime: 10)
        XCTAssertEqual(earlier.subtitleTime(at: 10), 12)
        let first = SubtitleTiming.Anchor(subtitleTime: 100, videoTime: 102)
        let value = try XCTUnwrap(SubtitleTiming.aligning(first: first, second: .init(subtitleTime: 1100, videoTime: 1103)))
        XCTAssertEqual(value.rate, 1.001, accuracy: 0.00001)
        XCTAssertEqual(value.subtitleTime(at: 1103), 1100, accuracy: 0.00001)
        XCTAssertNil(SubtitleTiming.aligning(first: first, second: .init(subtitleTime: 110, videoTime: 112)))
        XCTAssertNil(SubtitleTiming.aligning(first: first, second: .init(subtitleTime: 1000, videoTime: 1300)))
    }
    func testTimingStorageIsIsolatedByEpisodeReleaseAndSubtitle() {
        let name = "subtitle-tests-\(UUID())"; let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let value = SubtitleTiming(offset: 2.5, rate: 1.001)
        SubtitleTimingStore.save(value, episode: "episode", release: "a", subtitle: "ar-1", defaults: defaults)
        XCTAssertEqual(SubtitleTimingStore.load(episode: "episode", release: "a", subtitle: "ar-1", defaults: defaults), value)
        for (episode, release, subtitle) in [("other", "a", "ar-1"), ("episode", "b", "ar-1"), ("episode", "a", "ar-2")] {
            XCTAssertEqual(SubtitleTimingStore.load(episode: episode, release: release, subtitle: subtitle, defaults: defaults), .init())
        }
        SubtitleTimingStore.save(.init(offset: .infinity, rate: 0), episode: "episode", release: "a", subtitle: "ar-1", defaults: defaults)
        XCTAssertEqual(SubtitleTimingStore.load(episode: "episode", release: "a", subtitle: "ar-1", defaults: defaults), value)
    }
    @MainActor func testPausedTextUpdatesAndCorrectionRestoresOnlyForSameRelease() async throws {
        let id = "fixture:sync-\(UUID())", subtitle = "ar-sync"
        defer { UserDefaults.standard.removeObject(forKey: SubtitleTimingStore.key(episode: id, release: "a", subtitle: subtitle)) }
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Tracks", withExtension: "mp4"))
        let player = AVPlayer(url: url), tracks = PlaybackTracks()
        defer { tracks.detach(); player.replaceCurrentItem(with: nil) }
        let value = CachedSubtitle(id: subtitle, language: "ar", cues: [.init(start: 1, end: 2, text: "مرحباً")], releaseKey: "a")
        await tracks.attach(player: player, episodeID: id, subtitles: [], releaseKey: "a")
        tracks.selectCached(value)
        tracks.refreshText(at: 1.5); XCTAssertEqual(tracks.text, "مرحباً")
        tracks.adjustTiming(by: 1)
        tracks.refreshText(at: 1.5); XCTAssertEqual(tracks.text, "")
        tracks.refreshText(at: 2.5); XCTAssertEqual(tracks.text, "مرحباً")
        await tracks.attach(player: player, episodeID: id, subtitles: [], releaseKey: "a")
        tracks.selectCached(value); XCTAssertEqual(tracks.timing.offset, 1)
        await tracks.attach(player: player, episodeID: id, subtitles: [], releaseKey: "b")
        tracks.selectCached(value); XCTAssertEqual(tracks.selectedSubtitle, "off")
        var other = value; other.releaseKey = "b"
        tracks.selectCached(other); XCTAssertEqual(tracks.timing.offset, 0)
        tracks.off(); XCTAssertTrue(tracks.text.isEmpty); XCTAssertFalse(tracks.canAdjustTiming)
    }
}

private final class SubtitleSyncFixture: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!
        let data: Data, status: Int, headers: [String: String]
        if url.host == "media.example" {
            let range = request.value(forHTTPHeaderField: "Range")!
            XCTAssertTrue(["bytes=0-65535", "bytes=134464-199999"].contains(range))
            data = Data(repeating: 0, count: 65536); status = 206
            headers = ["Content-Range": "bytes " + range.dropFirst(6) + "/200000", "Content-Length":"65536"]
        } else {
            status = 200; headers = [:]
            let text: String
            if url.lastPathComponent == "manifest.json" { text = #"{"resources":["subtitles"],"idPrefixes":["kitsu:"],"types":["series"]}"# }
            else {
                XCTAssertTrue(url.absoluteString.contains("videoHash=0000000000030d40"))
                XCTAssertTrue(url.absoluteString.contains("videoSize=200000"))
                XCTAssertFalse(url.absoluteString.contains("secret")); XCTAssertFalse(url.absoluteString.contains("private"))
                text = #"{"subtitles":[{"id":"other","url":"https://subs.example/other.srt","lang":"ara","label":"Different edit"},{"id":"filename","url":"https://subs.example/file.srt","lang":"ara","movieReleaseName":"Show.01.Group.mkv"},{"id":"hash","url":"https://subs.example/hash.srt","lang":"eng","moviehashmatch":"true","label":"Different.Name"}]}"#
            }
            data = Data(text.utf8)
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data); client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() { }
}
