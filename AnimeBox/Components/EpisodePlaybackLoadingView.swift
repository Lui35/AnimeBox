import SwiftUI

struct EpisodePlaybackLoadingView: View {
    let anime: Anime
    let episode: Episode
    let message: String
    let error: String?
    let retry: () -> Void
    let continueOriginal: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var titleVisible = false

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            AnimeArtwork(anime: anime, usesBackground: true)
                .accessibilityHidden(true)
            LinearGradient(stops: [
                .init(color: CloudTheme.ink.opacity(0.32), location: 0),
                .init(color: CloudTheme.ink.opacity(0.70), location: 0.55),
                .init(color: CloudTheme.ink, location: 1)
            ], startPoint: .topTrailing, endPoint: .bottomLeading)
            if let error {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Playback unavailable", systemImage: "exclamationmark.triangle")
                        .font(.headline)
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(CloudTheme.muted)
                        .lineLimit(3)
                    HStack {
                        Button("Try Again", action: retry)
                        if let continueOriginal { Button("Continue original video", action: continueOriginal) }
                    }.frame(minHeight: 44)
                }
                .accessibilityIdentifier("episode-player-error")
                .padding(.horizontal, 22)
                .padding(.vertical, 10)
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    Text(anime.name)
                        .font(.title2.weight(.bold))
                        .lineLimit(2)
                    Text(episode.displayTitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.8))
                    HStack(spacing: 8) {
                        ProgressView().tint(CloudTheme.cyan).accessibilityHidden(true)
                        Text(message)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.white.opacity(0.8))
                            .contentTransition(.opacity)
                            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: message)
                    }
                    .padding(.top, 7)
                }
                .padding(22)
                .opacity(titleVisible || reduceMotion ? 1 : 0)
                .offset(y: titleVisible || reduceMotion ? 0 : 6)
                .onAppear {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.28)) { titleVisible = true }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("episode-player-loading")
            }
        }
        .foregroundStyle(.white)
    }
}
