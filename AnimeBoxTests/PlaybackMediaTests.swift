import AVFoundation
import XCTest
@testable import AnimeBox

final class PlaybackMediaTests: XCTestCase {
    @MainActor func testUnavailableSourceRequiresAnExplicitNewSelection() async throws {
        let player = PlaybackSession(renderVideo: false)
        defer { player.close() }
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        try player.open(missing)
        try await awaitPlayback { player.state != .opening }
        XCTAssertEqual(player.state, .failed)
        XCTAssertNotNil(player.error)
        XCTAssertFalse(player.isPlaying)
    }

    @MainActor func testMP4AndMatroskaPlaybackDecodeAudioAndEmbeddedSubtitles() async throws {
        for ext in ["mp4", "mkv"] {
            let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Tracks", withExtension: ext))
            let player = try await openFixturePlayback(url)
            let tracks = PlaybackTracks()
            defer { tracks.detach(); player.close() }
            try await DownloadedMedia.validate(url)
            tracks.attach(player: player, episodeID: "fixture:media-\(ext)", subtitles: [])
            XCTAssertEqual(tracks.audio.count, 2)
            let option = try XCTUnwrap(tracks.embedded.first)
            tracks.selectAudio(tracks.audio[1])
            tracks.selectEmbedded(option)
            player.play()
            try await awaitPlayback {
                player.hasDecodedAudio && player.presentationSize.width > 0
                    && player.embeddedSubtitleText?.contains("Prototype subtitle") == true
            }
            XCTAssertEqual(player.selectedAudioID, tracks.audio[1].id)
            let initialDelay = tracks.timing.offset
            tracks.adjustTiming(by: 0.25)
            XCTAssertEqual(tracks.timing.offset, initialDelay + 0.25)
            tracks.off()
        }
    }

    func testIntroDBSeparatesIntervalsAndKeepsPostCredits() throws {
        let payload = #"""
        {"imdb_id":"tt2560140","is_movie":false,"season":2,"episode":5,
        "intro":{"start_ms":12000,"end_ms":30000},"recap":{"start_sec":0,"end_sec":12},
        "outro":{"start_sec":60,"end_sec":72},"post_credits":{"start_sec":68,"end_sec":72}}
        """#
        let response = try JSONDecoder().decode(IntroDBSegments.self, from: Data(payload.utf8))
        XCTAssertTrue(response.matches(.init(imdbID: "tt2560140", season: 2, episode: 5)))
        XCTAssertFalse(response.matches(.init(imdbID: "tt2560140", season: 1, episode: 5)))
        let chapters = [PlaybackChapter(title: "Recap", start: 0), .init(title: "Main episode", start: 8)]
        let intervals = response.playbackIntervals(duration: 72, chapters: chapters)
        XCTAssertEqual(intervals[.recap]?.end, 8)
        XCTAssertEqual(intervals[.recap]?.provider, "File chapters")
        XCTAssertEqual(intervals[.intro]?.start, 12)
        XCTAssertEqual(intervals[.intro]?.end, 30)
        XCTAssertEqual(intervals[.outro]?.end, 68)
        XCTAssertEqual(intervals[.postCredits]?.start, 68)
        XCTAssertNil(response.playbackIntervals(duration: 20, chapters: [])[.intro])
        let empty = #"{"intro":{"start_sec":0,"end_sec":9},"recap":null,"no_intro":true,"no_recap":true,"outro":null,"no_outro":true}"#
        let noSegments = try JSONDecoder().decode(IntroDBSegments.self, from: Data(empty.utf8))
        XCTAssertTrue(noSegments.playbackIntervals(duration: 72, chapters: []).isEmpty)
    }

    func testIntroDBMovieRequestHasNoEpisodeQuery() throws {
        let base = URL(string: IntroDBClient.defaultEndpoint)!
        let url = try XCTUnwrap(IntroDBIdentity(imdbID: "tt0245429").request(base: base)?.url)
        XCTAssertEqual(url.path, "/segments")
        XCTAssertEqual(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
                       [.init(name: "imdb_id", value: "tt0245429"), .init(name: "is_movie", value: "true")])
        XCTAssertNil(IntroDBIdentity(imdbID: "tt2560140", season: 2).request(base: base))
    }

    @MainActor func testExternalASSRendersWithoutReloading() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Tracks", withExtension: "mkv"))
        let player = try await openFixturePlayback(url)
        let tracks = PlaybackTracks()
        defer { tracks.detach(); player.close() }
        tracks.attach(player: player, episodeID: "fixture:external-ass", subtitles: [])
        let script = #"""
        [Script Info]
        ScriptType: v4.00+
        PlayResX: 320
        PlayResY: 180
        [V4+ Styles]
        Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
        Style: Default,Arial,22,&H0000FFFF,&H000000FF,&H00000000,&H80000000,0,0,0,0,100,100,0,0,1,2,0,8,10,10,10,1
        [Events]
        Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
        Dialogue: 0,0:00:00.00,0:00:12.00,Default,,0,0,0,,Styled fixture
        """#
        player.seek(to: 4)
        try await awaitPlayback { player.position >= 3.9 }
        tracks.selectCached(.init(id: "styled", language: "en", cues: [], styledScript: script))
        try await awaitPlayback { player.embeddedSubtitleText?.contains("Styled fixture") == true }
        XCTAssertEqual(player.state, .ready)
        XCTAssertEqual(player.position, 4, accuracy: 0.5)
        XCTAssertTrue(tracks.canAdjustTiming)
        tracks.off()
        try await awaitPlayback { player.embeddedSubtitleText?.contains("Styled fixture") != true }
        XCTAssertEqual(player.position, 4, accuracy: 0.5)
    }

    @MainActor func testConfiguredSourcesIfPrivateProbeInstalled() async throws {
        let file = URL.documentsDirectory.appending(path: "AIOPlaybackProbe.json")
        guard FileManager.default.fileExists(atPath: file.path) else { throw XCTSkip("Private live sources are not installed") }
        defer { try? FileManager.default.removeItem(at: file) }
        struct Sample: Decodable {
            let id: Int
            let url: URL
            let headers: [String: String]
        }
        let samples = try JSONDecoder().decode([Sample].self, from: Data(contentsOf: file))
        for source in samples {
            let player = PlaybackSession(renderVideo: false)
            defer { player.close() }
            try player.open(source.url, headers: source.headers)
            do {
                try await awaitPlayback { player.state != .opening }
                guard player.state == .ready else { XCTFail("Sample \(source.id) did not open"); continue }
                player.play()
                try await awaitPlayback { player.position > 0.5 && player.hasDecodedAudio && player.presentationSize.width > 0 }
                player.seek(to: 30)
                try await awaitPlayback { player.position >= 30.2 }
            } catch {
                XCTFail("Sample \(source.id) did not decode and seek")
            }
        }
    }
}

@MainActor
func awaitPlayback(timeout: TimeInterval = 18, until ready: () -> Bool) async throws {
    let deadline = Date().addingTimeInterval(timeout)
    while !ready() {
        guard Date() < deadline else { throw FixturePlaybackError.timeout }
        try await Task.sleep(for: .milliseconds(75))
    }
}

@MainActor
func openFixturePlayback(_ url: URL) async throws -> PlaybackSession {
    let session = PlaybackSession(renderVideo: false)
    do {
        try session.open(url)
        try await awaitPlayback { session.state != .opening }
        guard session.state == .ready else { throw FixturePlaybackError.open }
        return session
    } catch {
        session.close()
        throw error
    }
}

private enum FixturePlaybackError: Error { case timeout, open }

enum PlaybackTestClock {
    static func configure(_ player: AVPlayer) {
        #if targetEnvironment(simulator)
        // The Home PC transport tests check its HLS output and seeks using the host clock.
        player.sourceClock = CMClockGetHostTimeClock()
        #endif
    }
}
