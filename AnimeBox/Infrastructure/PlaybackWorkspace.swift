import SwiftUI

/// A nonmodal inspector: opening subtitle results never covers the playing video.
struct PlaybackWorkspace<Video: View, Inspector: View>: View {
    let player: PlaybackSession?
    let tracks: PlaybackTracks
    @Binding var selection: PlaybackPanelTab?
    var onReplay: () -> Void = { }
    @ViewBuilder let inspector: (PlaybackPanelTab) -> Inspector
    @ViewBuilder let video: () -> Video
    var body: some View {
        GeometryReader { geometry in
            if let selection {
                if geometry.size.width > geometry.size.height {
                    HStack(spacing: 0) {
                        preview.frame(maxWidth: .infinity)
                        Divider().overlay(.white.opacity(0.15))
                        inspector(selection).frame(width: min(380, geometry.size.width * 0.46))
                    }
                } else {
                    VStack(spacing: 0) {
                        preview.frame(height: max(180, geometry.size.height * 0.4))
                        Divider().overlay(.white.opacity(0.15))
                        inspector(selection).frame(maxHeight: .infinity)
                    }
                }
            } else { video() }
        }.background(.black)
    }
    @ViewBuilder private var preview: some View {
        if let player, player.state == .ready || player.state == .ended {
            SubtitleComparisonVideo(player: player, tracks: tracks, onReplay: onReplay)
        } else {
            Color.black
        }
    }
}

private struct SubtitleComparisonVideo: View {
    @ObservedObject var player: PlaybackSession
    @ObservedObject var tracks: PlaybackTracks
    let onReplay: () -> Void
    @State private var lastPreviewedSubtitle: String?
    @AppStorage("playback.subtitleReplayOnChange") private var replayOnChange = false
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Label("Live preview", systemImage: "play.rectangle").font(.caption.weight(.semibold)).foregroundStyle(CloudTheme.cyan)
                Spacer()
                Text(PlaybackTimeFormatter.string(player.position)).font(.caption.monospacedDigit()).accessibilityIdentifier("subtitle-preview-time")
            }.padding(.horizontal, 12).padding(.vertical, 6)
            ZStack {
                Color.black
                PlaybackSurface(player: player)
                    .allowsHitTesting(false)
                SubtitleOverlay(tracks: tracks, controlsVisible: false)
            }.frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
                .accessibilityElement(children: .ignore).accessibilityLabel("Video preview").accessibilityIdentifier("subtitle-comparison-video")
            HStack(spacing: 8) {
                control("Back five seconds", icon: "gobackward.5") { seek(by: -5, play: false) }
                control(player.isPlaying ? "Pause preview" : "Play preview", icon: player.isPlaying ? "pause.fill" : "play.fill") {
                    if player.isPlaying { player.pause() } else { player.play() }
                }
                Button { seek(by: -10, play: true) } label: {
                    Label("Replay 10s", systemImage: "arrow.counterclockwise").font(.caption.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
                }.accessibilityLabel("Replay last ten seconds")
                control("Forward five seconds", icon: "goforward.5") { seek(by: 5, play: false) }
            }.padding(.horizontal, 8).background(CloudTheme.ink)
        }
        .foregroundStyle(.white).buttonStyle(.plain)
        .onAppear { lastPreviewedSubtitle = tracks.selectedSubtitle }
        .onChange(of: tracks.selectedSubtitle) { _, value in
            if value == "off" { lastPreviewedSubtitle = nil }
            replayReadySelection()
        }
        .onChange(of: tracks.isLoadingSubtitle) { _, _ in replayReadySelection() }
    }
    private func replayReadySelection() {
        guard replayOnChange, !tracks.isLoadingSubtitle, tracks.selectedSubtitle != "off",
              !tracks.subtitleCues.isEmpty || tracks.selectedSubtitle.hasPrefix("embedded:"),
              lastPreviewedSubtitle != tracks.selectedSubtitle else { return }
        lastPreviewedSubtitle = tracks.selectedSubtitle
        seek(by: -5, play: true)
    }
    private func control(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).frame(width: 44, height: 44) }.accessibilityLabel(title)
    }
    private func seek(by offset: Double, play: Bool) {
        onReplay()
        player.seek(to: player.position + offset)
        if play { player.play() }
    }
}
