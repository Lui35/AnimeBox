import AVFoundation
import SwiftUI

/// A nonmodal inspector: opening subtitle results never covers the playing video.
struct PlaybackWorkspace<Video: View, Inspector: View>: View {
    let player: AVPlayer
    let tracks: PlaybackTracks
    let mode: Anime4KPlaybackMode
    let pictureInPicture: PlaybackPictureInPicture
    @Binding var selection: PlaybackPanelTab?
    var onReplay: () -> Void = { }
    @ViewBuilder let inspector: (PlaybackPanelTab) -> Inspector
    @ViewBuilder let video: () -> Video
    var body: some View {
        GeometryReader { geometry in
            if let selection {
                if geometry.size.width > geometry.size.height {
                    HStack(spacing: 0) {
                        comparisonVideo.frame(maxWidth: .infinity)
                        Divider().overlay(.white.opacity(0.15))
                        inspector(selection).frame(width: min(380, geometry.size.width * 0.46))
                    }
                } else {
                    VStack(spacing: 0) {
                        comparisonVideo.frame(height: max(180, geometry.size.height * 0.4))
                        Divider().overlay(.white.opacity(0.15))
                        inspector(selection).frame(maxHeight: .infinity)
                    }
                }
            } else { video() }
        }.background(.black)
    }
    private var comparisonVideo: some View {
        SubtitleComparisonVideo(player: player, tracks: tracks, mode: mode, pictureInPicture: pictureInPicture, onReplay: onReplay)
    }
}

private struct SubtitleComparisonVideo: View {
    let player: AVPlayer
    @ObservedObject var tracks: PlaybackTracks
    let mode: Anime4KPlaybackMode
    let pictureInPicture: PlaybackPictureInPicture
    let onReplay: () -> Void
    @State private var playing = false
    @State private var seconds = 0.0
    @State private var observer: Any?
    @State private var lastPreviewedSubtitle: String?
    @AppStorage("playback.subtitleReplayOnChange") private var replayOnChange = false
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Label("Live preview", systemImage: "play.rectangle").font(.caption.weight(.semibold)).foregroundStyle(CloudTheme.cyan)
                Spacer()
                Text(PlaybackTimeFormatter.string(seconds)).font(.caption.monospacedDigit()).accessibilityIdentifier("subtitle-preview-time")
            }.padding(.horizontal, 12).padding(.vertical, 6)
            ZStack {
                Color.black
                PlaybackSurface(player: player, mode: mode, pictureInPicture: pictureInPicture)
                    .allowsHitTesting(false)
                SubtitleOverlay(tracks: tracks, controlsVisible: false)
            }.frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
                .accessibilityElement(children: .ignore).accessibilityLabel("Video preview").accessibilityIdentifier("subtitle-comparison-video")
            HStack(spacing: 8) {
                control("Back five seconds", icon: "gobackward.5") { seek(by: -5, play: false) }
                control(playing ? "Pause preview" : "Play preview", icon: playing ? "pause.fill" : "play.fill") {
                    if player.rate == 0 { player.play() } else { player.pause() }
                    playing = player.rate != 0
                }
                Button { seek(by: -10, play: true) } label: {
                    Label("Replay 10s", systemImage: "arrow.counterclockwise").font(.caption.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
                }.accessibilityLabel("Replay last ten seconds")
                control("Forward five seconds", icon: "goforward.5") { seek(by: 5, play: false) }
            }.padding(.horizontal, 8).background(CloudTheme.ink)
        }
        .foregroundStyle(.white).buttonStyle(.plain)
        .onAppear {
            playing = player.rate != 0
            lastPreviewedSubtitle = tracks.selectedSubtitle
            seconds = player.currentTime().seconds.isFinite ? player.currentTime().seconds : 0
            observer = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.2, preferredTimescale: 600), queue: .main) { time in
                seconds = time.seconds.isFinite ? time.seconds : 0; playing = player.rate != 0
            }
        }
        .onDisappear { if let observer { player.removeTimeObserver(observer) }; observer = nil }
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
        let current = player.currentTime().seconds
        guard current.isFinite else { return }
        onReplay()
        let duration = player.currentItem?.duration.seconds ?? 0
        let target = min(max(0, current + offset), duration.isFinite && duration > 0 ? duration : .greatestFiniteMagnitude)
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { finished in
            if finished, play, player.currentItem != nil { player.play() }
        }
    }
}
