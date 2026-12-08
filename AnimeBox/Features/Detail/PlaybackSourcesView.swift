import SwiftUI

struct PlaybackSourcesView: View {
    let anime: Anime
    let episode: Episode
    let position: Double
    let results: [StreamCandidate]
    let loading: Bool
    let error: String?
    let hasDownload: Bool
    let select: (StreamCandidate) -> Void
    let playDownload: () -> Void
    let retry: () -> Void
    let close: () -> Void

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                header
                Text("Sources").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                if hasDownload {
                    Button(action: playDownload) {
                        Label("Play download", systemImage: "arrow.down.circle.fill")
                            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                            .padding(.horizontal, 14)
                            .cloudPanel()
                    }.buttonStyle(.plain)
                }
                ForEach(results) { candidate in
                    Button { select(candidate) } label: {
                        sourceRow(candidate)
                    }.buttonStyle(.plain)
                }
                if loading { ProgressView("Finding sources…").padding(.vertical, 10) }
                if let error {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(error).font(.subheadline).foregroundStyle(CloudTheme.muted)
                        Button("Retry sources", action: retry).frame(minHeight: 44)
                    }
                }
            }
            .padding(18)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .background { CloudBackground() }
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack {
                Button(action: close) {
                    Image(systemName: "chevron.left").frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Back to episodes")
                Spacer()
            }
            .padding(.horizontal, 10)
            .background(CloudTheme.ink)
        }
        .accessibilityIdentifier("episode-sources")
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 16) {
            Group {
                if let image = episode.imageURL {
                    RemoteArtwork(url: image)
                } else {
                    AnimeArtwork(anime: anime)
                }
            }
            .frame(width: 90, height: 112)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 7) {
                Text(anime.name).font(.title2.bold())
                Text(episode.name.isEmpty ? episode.displayTitle : episode.name)
                    .font(.subheadline).foregroundStyle(CloudTheme.muted)
                if position >= 3 {
                    Label("Resume at \(PlaybackTimeFormatter.string(position))", systemImage: "clock")
                        .font(.caption.weight(.semibold)).foregroundStyle(CloudTheme.cyan)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.bottom, 10)
    }

    private func sourceRow(_ source: StreamCandidate) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                Text(source.providerLabel).font(.caption.weight(.bold)).foregroundStyle(CloudTheme.cyan)
                Spacer(minLength: 6)
                if let quality = source.qualityLabel {
                    Text(quality)
                        .font(.caption2.bold()).padding(.horizontal, 8).padding(.vertical, 4)
                        .background(CloudTheme.cyan.opacity(0.12), in: Capsule())
                }
            }
            Text(source.releaseLabel).font(.subheadline.weight(.semibold)).lineLimit(3)
            if let details = source.providerDescription, details != source.releaseLabel, !details.isEmpty {
                Text(details).font(.caption).foregroundStyle(CloudTheme.muted).lineLimit(5)
            }
            let subtitles = Set(source.subtitles.map { TrackLanguage.name($0.lang) }).sorted()
            if !subtitles.isEmpty || (source.videoSize ?? 0) > 0 {
                HStack(spacing: 10) {
                    if let size = source.videoSize, size > 0 {
                        Text(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
                    }
                    if !subtitles.isEmpty {
                        Label(subtitles.joined(separator: ", "), systemImage: "captions.bubble")
                    }
                }.font(.caption).foregroundStyle(CloudTheme.muted)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cloudPanel()
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
