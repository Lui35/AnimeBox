import AVFoundation
import Foundation
import GMPlayerKit

/// Repackages compatible MKV streams as local HLS without changing the video pixels.
/// Retain this object until AVPlayer releases its item so the loopback server stays alive.
final class MatroskaPlayback {
    private let playback: GMStreamingPlayback
    var asset: AVURLAsset { playback.asset }
    private init(_ playback: GMStreamingPlayback) { self.playback = playback }

    static func isMatroska(_ url: URL, filename: String? = nil) -> Bool {
        if url.isFileURL, let handle = try? FileHandle(forReadingFrom: url) {
            defer { try? handle.close() }
            return (try? handle.read(upToCount: 4)) == Data([0x1a, 0x45, 0xdf, 0xa3])
        }
        return [url.pathExtension, (filename as NSString?)?.pathExtension ?? ""].contains { ["mkv", "webm"].contains($0.lowercased()) }
    }

    static func prepare(_ url: URL, openingTimeout: TimeInterval? = nil) async throws -> MatroskaPlayback {
        try Task.checkCancellation()
        let value = try await Task.detached(priority: .userInitiated) {
            do {
                let result = try GMStreamingEngine.makePlayback(input: url.isFileURL ? url.path : url.absoluteString, engine: .loopback, openingTimeout: openingTimeout)
                let audio = result.session.tracks.filter { $0.kind == .audio }
                guard (openingTimeout == nil && audio.isEmpty) || audio.contains(where: \.avfCompatible) else { throw CompatibilityError.audio }
                return MatroskaPlayback(result)
            } catch let error as CompatibilityError { throw error }
            catch { throw CompatibilityError.open }
        }.value
        try Task.checkCancellation()
        return value
    }

    static func validateDownload(_ url: URL) async throws {
        do {
            let probe = try await GMRemuxer.probe(url.path)
            guard probe.hasPlayableVideo else { throw CompatibilityError.video }
            guard probe.audioStreams.isEmpty || probe.hasPlayableAudio else { throw CompatibilityError.audio }
        } catch let error as CompatibilityError { throw error }
        catch { throw CompatibilityError.open }
    }

    enum CompatibilityError: LocalizedError {
        case audio, video, open
        var errorDescription: String? {
            switch self {
            case .audio: "This release uses audio the phone cannot play. Choose an AAC or Dolby audio release, or use Home PC to convert its audio."
            case .video: "This release uses unsupported video. Choose an H.264 or HEVC release."
            case .open: "This release could not be prepared. Try another playback source."
            }
        }
    }
}

/// Keep the successful item and its remux server together when trying alternate releases.
@MainActor
struct OnlinePlayback {
    let source: StreamCandidate
    let player: AVPlayer
    let remux: MatroskaPlayback?

    static func prepare(_ candidates: [StreamCandidate], onAttempt: (Int) -> Void = { _ in }) async throws -> Self {
        var lastError: Error = APIError.emptyPlayback
        for (index, source) in candidates.enumerated() {
            try Task.checkCancellation()
            onAttempt(index + 1)
            do {
                guard source.headers.isEmpty else {
                    throw APIError.message("This release requires media headers. Enable proxying in AIOStreams.")
                }
                let remux = source.isMatroska ? try await MatroskaPlayback.prepare(source.url, openingTimeout: 20) : nil
                let item = AVPlayerItem(asset: remux?.asset ?? AVURLAsset(url: source.url))
                let player = AVPlayer(playerItem: item)
                let clock = ContinuousClock()
                // Local HLS must mux its first segment from the remote MKV before AVPlayer becomes ready.
                let deadline = clock.now + .seconds(remux == nil ? 12 : 28)
                while item.status == .unknown, clock.now < deadline {
                    try await Task.sleep(for: .milliseconds(100))
                }
                guard item.status == .readyToPlay else {
                    player.replaceCurrentItem(with: nil)
                    throw item.error ?? MatroskaPlayback.CompatibilityError.open
                }
                if remux == nil {
                    let group = try? await item.asset.loadMediaSelectionGroup(for: .audible)
                    if group?.options.isEmpty != false {
                        let audio = try await item.asset.loadTracks(withMediaType: .audio)
                        guard !audio.isEmpty else {
                            player.replaceCurrentItem(with: nil)
                            throw MatroskaPlayback.CompatibilityError.audio
                        }
                    }
                }
                try Task.checkCancellation()
                return Self(source: source, player: player, remux: remux)
            } catch {
                try Task.checkCancellation()
                lastError = error
            }
        }
        throw lastError
    }
}
