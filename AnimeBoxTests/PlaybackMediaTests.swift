import AVFoundation
import Metal
import XCTest
import UIKit
@testable import AnimeBox

final class PlaybackMediaTests: XCTestCase {
    @MainActor func testOnlinePreparationOpensOnlyTheSelectedSource() async throws {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        do {
            _ = try await OnlinePlayback.prepare(StreamCandidate(url: missing, title: "", subtitles: [], headers: [:]))
            XCTFail("An unavailable release must surface an error")
        } catch { }

        let good = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Tracks", withExtension: "mp4"))
        let prepared = try await OnlinePlayback.prepare(StreamCandidate(url: good, title: "", subtitles: [], headers: [:]))
        defer { prepared.player.replaceCurrentItem(with: nil) }
        XCTAssertEqual(prepared.player.currentItem?.status, .readyToPlay)
    }

    @MainActor func testReportedEpisodesIfPrivateProbeInstalled() async throws {
        let file = URL.documentsDirectory.appending(path: "EpisodeSourceProbe.json")
        guard FileManager.default.fileExists(atPath: file.path) else { throw XCTSkip("Private episode probe is not installed") }
        defer { try? FileManager.default.removeItem(at: file) }
        struct Probe: Decodable { let episode: Int; let response: Data }
        let probes = try JSONDecoder().decode([Probe].self, from: Data(contentsOf: file))
        XCTAssertEqual(probes.map(\.episode), [50, 51, 52])
        for probe in probes {
            let candidates = try AIOStreamsClient.decode(probe.response).filter {
                $0.headers.isEmpty && SubtitleAddons.matchesEpisode($0.filename, absolute: probe.episode,
                    season: 1, episode: probe.episode, allowOtherSeasons: true)
            }
            let ready: OnlinePlayback
            do {
                ready = try await OnlinePlayback.prepare(XCTUnwrap(candidates.first))
            } catch {
                XCTFail("Episode \(probe.episode) did not open its selected source.")
                continue
            }
            defer { ready.player.replaceCurrentItem(with: nil) }
            let item = try XCTUnwrap(ready.player.currentItem)
            let audio = try await item.asset.loadMediaSelectionGroup(for: .audible)
            XCTAssertFalse(audio?.options.isEmpty ?? true, "Episode \(probe.episode) must have playable audio")
            let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
            item.add(output)
            ready.player.isMuted = true
            ready.player.play()
            var frame = false
            for _ in 0..<150 {
                if output.copyPixelBuffer(forItemTime: ready.player.currentTime(), itemTimeForDisplay: nil) != nil { frame = true; break }
                if item.status == .failed { break }
                try await Task.sleep(for: .milliseconds(100))
            }
            XCTAssertTrue(frame, "Episode \(probe.episode) must deliver a decoded frame")
        }
    }

    @MainActor
    func testRealMP4AudioAndEmbeddedSubtitleReachSharedOverlay() async throws {
        try AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try AVAudioSession.sharedInstance().setActive(true)
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Tracks", withExtension: "mp4"))
        let asset = AVURLAsset(url: url)
        let item = AVPlayerItem(asset: asset)
        let player = AVPlayer()
        PlaybackTestClock.configure(player)
        player.replaceCurrentItem(with: item)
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

    @MainActor
    func testMatroskaUsesNativeAudioSubtitleOverlayAndVideoOutput() async throws {
        try AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try AVAudioSession.sharedInstance().setActive(true)
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Tracks", withExtension: "mkv"))
        XCTAssertTrue(MatroskaPlayback.isMatroska(url))
        try await MatroskaPlayback.validateDownload(url)
        let remux = try await MatroskaPlayback.prepare(url)
        let playable = try await remux.asset.load(.isPlayable)
        XCTAssertTrue(playable)
        let item = AVPlayerItem(asset: remux.asset)
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        item.add(output)
        let player = AVPlayer()
        PlaybackTestClock.configure(player)
        player.replaceCurrentItem(with: item)
        let tracks = PlaybackTracks()
        defer { tracks.detach(); player.pause(); player.replaceCurrentItem(with: nil); withExtendedLifetime(remux) {} }
        await tracks.attach(player: player, episodeID: "fixture:mkv-tracks", subtitles: [])
        XCTAssertEqual(tracks.audio.count, 2)
        let subtitle = try XCTUnwrap(tracks.embedded.first)
        tracks.selectEmbedded(subtitle)
        tracks.selectAudio(tracks.audio[1])
        player.play()
        var frame = false, text = false
        for _ in 0..<100 {
            if output.copyPixelBuffer(forItemTime: player.currentTime(), itemTimeForDisplay: nil) != nil { frame = true }
            text = text || tracks.text.contains("Prototype subtitle")
            if frame && text { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertTrue(frame, "The native video output used by Anime4K must receive frames")
        XCTAssertTrue(text, "ASS converted to WebVTT must reach the shared subtitle overlay")
        XCTAssertEqual(tracks.selectedAudio, tracks.audio[1].displayName)
    }

    @MainActor
    func testConfiguredSourceIfPrivateProbeInstalled() async throws {
        let file = URL.documentsDirectory.appending(path: "AIOPlaybackProbe.json")
        guard FileManager.default.fileExists(atPath: file.path) else { throw XCTSkip("Private real-source probe is not installed") }
        defer { try? FileManager.default.removeItem(at: file) }
        struct Source: Decodable { var url: URL }
        let source = try JSONDecoder().decode(Source.self, from: Data(contentsOf: file))
        let remux = try await MatroskaPlayback.prepare(source.url)
        let item = AVPlayerItem(asset: remux.asset)
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        item.add(output)
        let player = AVPlayer()
        PlaybackTestClock.configure(player)
        player.replaceCurrentItem(with: item)
        player.isMuted = true
        defer { player.pause(); player.replaceCurrentItem(with: nil); withExtendedLifetime(remux) {} }
        let tracks = PlaybackTracks()
        await tracks.attach(player: player, episodeID: "private:probe", subtitles: [])
        defer { tracks.detach() }
        XCTAssertGreaterThan(tracks.audio.count, 0)
        XCTAssertGreaterThan(tracks.embedded.count, 0)
        if let subtitle = tracks.embedded.first { tracks.selectEmbedded(subtitle) }
        player.play()
        var frame = false
        for _ in 0..<600 {
            if output.copyPixelBuffer(forItemTime: player.currentTime(), itemTimeForDisplay: nil) != nil { frame = true; break }
            if item.status == .failed { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertTrue(frame, "Configured source must produce a native decoded frame")
    }

    func testAnime4KProcessesAnActualMetalFrame() async throws {
        guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("No Metal device in this environment") }
        let result = await Anime4KBenchmarkRunner.measure(mode: .modeAFast, targetWidth: 1280, targetHeight: 720)
        XCTAssertNil(result.errorDescription, result.errorDescription ?? "")
        XCTAssertNotNil(result.averageMilliseconds)
    }
}

@MainActor
final class PlaybackTestSurface {
    private let window: UIWindow
    private let layer: AVPlayerLayer
    private let previousWindow: UIWindow?
    init(player: AVPlayer) {
        previousWindow = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first { $0.isKeyWindow }
        if let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first {
            window = UIWindow(windowScene: scene)
        } else { window = UIWindow(frame: UIScreen.main.bounds) }
        let controller = UIViewController()
        layer = AVPlayerLayer(player: player)
        layer.frame = CGRect(x: 0, y: 0, width: 320, height: 180)
        controller.view.layer.addSublayer(layer)
        window.rootViewController = controller
        window.makeKeyAndVisible()
    }
    func close() { layer.player = nil; window.isHidden = true; previousWindow?.makeKeyAndVisible() }
}

enum PlaybackTestClock {
    static func configure(_ player: AVPlayer) {
        #if targetEnvironment(simulator)
        // Headless simulator audio clocks can stall; this checks video/subtitle timing, not device A/V drift.
        player.sourceClock = CMClockGetHostTimeClock()
        #endif
    }
}
