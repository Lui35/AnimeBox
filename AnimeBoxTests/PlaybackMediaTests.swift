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
