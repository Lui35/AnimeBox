import SwiftUI

struct PlaybackControls<NextEpisode: View>: View {
    let player: PlaybackSession?
    var hasSources: Bool
    let areVisible: Bool
    let onInteraction: (Bool) -> Void
    let toggleFullscreen: () -> Void
    var selectedPanel: PlaybackPanelTab?
    var onOpenPanel: ((PlaybackPanelTab) -> Void)? = nil
    var inline = false
    @AppStorage("playback.seekInterval") private var seekInterval = 15
    @ViewBuilder let nextEpisode: () -> NextEpisode
    @State private var scrubPosition: Double?
    @State private var currentTime = 0.0
    @State private var duration = 0.0
    @State private var isPlaying = false
    private var isReady: Bool { player?.state == .ready || player?.state == .ended }

    var body: some View {
        Group {
            if inline {
                VStack(spacing: 12) {
                    timeline
                    transport
                    if let onOpenPanel { PlaybackPanelLauncher(onSelect: onOpenPanel, selection: selectedPanel, playbackReady: isReady, sourcesReady: hasSources) }
                    nextEpisode()
                }.padding(.horizontal, 12)
            } else {
                ZStack {
                    if areVisible {
                        LinearGradient(colors: [.black.opacity(0.25), .clear, .black.opacity(0.8)], startPoint: .top, endPoint: .bottom)
                            .allowsHitTesting(false)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .bottomTrailing) {
                    if areVisible {
                        VStack(alignment: .trailing, spacing: 8) {
                            nextEpisode()
                            HStack(spacing: 6) {
                                transport
                                timeline
                            }
                            .padding(.horizontal, 6)
                            .background(.black.opacity(0.76), in: RoundedRectangle(cornerRadius: 16))
                        }
                        .padding(.horizontal, 12)
                        .padding(.bottom, 8)
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .task(id: player.map(ObjectIdentifier.init)) {
            while !Task.isCancelled {
                currentTime = player?.position ?? 0
                duration = player?.duration ?? 0
                let playing = player?.isPlaying == true
                if isPlaying != playing {
                    isPlaying = playing
                    onInteraction(scrubPosition != nil)
                }
                if player == nil { break }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    private var transport: some View {
        HStack(spacing: inline ? 24 : 0) {
            transportButton("Go back \(skipSeconds) seconds", icon: "gobackward.\(skipSeconds)", size: inline ? 56 : 44) {
                skip(by: -Double(skipSeconds))
            }
            transportButton(isPlaying ? "Pause" : "Play", icon: isPlaying ? "pause.fill" : "play.fill", size: inline ? 76 : 44) {
                togglePlayback()
            }
            .overlay {
                if inline {
                    PlaybackFullscreenSwipe(onTap: {
                        togglePlayback()
                        onInteraction(false)
                    }, toggleFullscreen: toggleFullscreen)
                    .accessibilityHidden(true)
                }
            }
            transportButton("Go forward \(skipSeconds) seconds", icon: "goforward.\(skipSeconds)", size: inline ? 56 : 44) {
                skip(by: Double(skipSeconds))
            }
        }
        .disabled(!isReady)
        .allowsHitTesting(isReady)
        .opacity(isReady ? 1 : 0.55)
    }

    private func transportButton(_ title: String, icon: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button {
            action()
            onInteraction(false)
        } label: {
            Image(systemName: icon)
                .font(.system(size: size * 0.43, weight: .medium))
                .frame(width: size, height: size)
                .background(inline ? .black.opacity(0.45) : .clear, in: Circle())
                .overlay { if inline { Circle().stroke(.white.opacity(0.2), lineWidth: 1) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private var timeline: some View {
        VStack(spacing: 0) {
            Slider(
                value: Binding(get: { min(scrubPosition ?? currentTime, max(duration, 1)) }, set: { setScrubPosition($0) }),
                in: 0...max(duration, 1),
                onEditingChanged: scrubStateChanged
            )
            .disabled(!isReady || duration <= 0)
            .tint(CloudTheme.cyan)
            .background { Capsule().fill(.white.opacity(0.22)).frame(height: 3).padding(.horizontal, 16) }
            .accessibilityLabel("Playback position")
            .accessibilityValue(PlaybackTimeFormatter.string(scrubPosition ?? currentTime))
            HStack {
                Text(PlaybackTimeFormatter.string(scrubPosition ?? currentTime))
                Spacer()
                Text("−\(PlaybackTimeFormatter.string(max(0, duration - currentTime)))")
            }
            .font(.caption.monospacedDigit())
            .accessibilityHidden(true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, inline ? 6 : 2)
        .background(inline ? .black.opacity(0.55) : .clear, in: RoundedRectangle(cornerRadius: 18))
    }

    private var skipSeconds: Int { [10, 15, 30].contains(seekInterval) ? seekInterval : 15 }

    private func togglePlayback() {
        guard let player, isReady else { return }
        if player.isPlaying { player.pause() } else { player.play() }
    }

    private func skip(by seconds: Double) {
        guard let player else { return }
        player.seek(to: player.position + seconds)
    }

    private func setScrubPosition(_ seconds: Double) {
        if scrubPosition == nil { player?.seek(to: seconds) } else { scrubPosition = seconds }
    }

    private func scrubStateChanged(_ editing: Bool) {
        if editing { scrubPosition = currentTime }
        else if let position = scrubPosition {
            player?.seek(to: position)
            scrubPosition = nil
        }
        onInteraction(editing)
    }
}
