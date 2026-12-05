import AVFoundation
import Metal
import XCTest
@testable import AnimeBox

final class PlaybackMediaTests: XCTestCase {
    @MainActor
    func testRealMP4AudioAndEmbeddedSubtitleReachSharedOverlay() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Tracks", withExtension: "mp4"))
        let asset = AVURLAsset(url: url)
        let item = AVPlayerItem(asset: asset)
        let player = AVPlayer(playerItem: item)
        let tracks = PlaybackTracks()
        defer { tracks.detach(); player.pause(); player.replaceCurrentItem(with: nil) }
        await tracks.attach(player: player, episodeID: "fixture:media-tracks", subtitles: [])
        XCTAssertEqual(tracks.audio.count, 2)
        XCTAssertGreaterThanOrEqual(tracks.embedded.count, 1)
        guard tracks.audio.count == 2, let subtitle = tracks.embedded.first else { return }
        tracks.selectAudio(tracks.audio[1])
        XCTAssertEqual(tracks.selectedAudio, tracks.audio[1].displayName)
        tracks.selectEmbedded(subtitle)
        player.play()
        for _ in 0..<60 {
            if tracks.text.contains("Prototype subtitle") { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertEqual(tracks.text, "Prototype subtitle")
        tracks.off(); XCTAssertEqual(tracks.text, "")
    }

    func testAnime4KProcessesAnActualMetalFrame() async throws {
        guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("No Metal device in this environment") }
        let result = await Anime4KBenchmarkRunner.measure(mode: .modeAFast, targetWidth: 1280, targetHeight: 720)
        XCTAssertNil(result.errorDescription, result.errorDescription ?? "")
        XCTAssertNotNil(result.averageMilliseconds)
    }
}
