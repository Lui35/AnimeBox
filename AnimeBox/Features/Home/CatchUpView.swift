import SwiftUI

struct CatchUpItem: Identifiable {
    var id: String { anime.id }
    var anime: Anime
    var released: Int
    var watched: Int
    var nextAiring: Date?
    var nextEpisode: Int?
    var remaining: Int { max(0, released - watched) }
}

struct CatchUpView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var library: LibraryStore
    @State private var items: [CatchUpItem] = []
    @State private var loading = false
    @State private var failed = false
    @State private var revision = 0
    private var following: [Anime] { library.favorites.filter { [LibraryCategory.watchingNow, .rewatching].contains(library.category(for: $0) ?? .favorites) } }
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            SectionHeading(title: "Daily catch-up", subtitle: "From your personal shelf")
            if loading && items.isEmpty { ProgressView("Checking your series…") }
            else if following.isEmpty {
                Text("Save a series to Watching Now to see released episodes and upcoming airings here.").foregroundStyle(CloudTheme.muted).font(.subheadline)
            } else if failed && items.isEmpty {
                Text("Could not refresh your shelf. Your downloads and saved progress are available in Library.").foregroundStyle(CloudTheme.muted).font(.subheadline)
            } else if items.isEmpty {
                Text("You’re caught up. Check back after the next airing.").foregroundStyle(CloudTheme.muted)
            }
            ForEach(items) { item in
                NavigationLink(value: item.anime) {
                    HStack(spacing: 14) {
                        RemoteArtwork(url: item.anime.imageURL).frame(width: 54, height: 76).clipShape(RoundedRectangle(cornerRadius: 10))
                        VStack(alignment: .leading, spacing: 6) {
                            Text(item.anime.name).font(.headline).foregroundStyle(.white)
                            if item.remaining > 0 {
                                Text("\(item.remaining) to catch up · \(item.watched)/\(item.released) watched").font(.caption).foregroundStyle(CloudTheme.cyan)
                            }
                            if let date = item.nextAiring {
                                Text("Episode \(item.nextEpisode ?? (item.released + 1)) · \(date.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption).foregroundStyle(CloudTheme.muted)
                            }
                        }
                        Spacer(minLength: 0); Image(systemName: "chevron.right").foregroundStyle(CloudTheme.muted)
                    }.padding(12).cloudPanel()
                }.buttonStyle(.plain)
            }
        }.padding(.horizontal, 20)
        .task(id: following.map(\.id).joined(separator: ",") + ":\(revision):\(model.refreshRevision)") { await refresh() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in revision += 1 }
        .onReceive(library.seenStatusChanged) { _ in revision += 1 }
    }
    private func refresh() async {
        loading = true; failed = false
        defer { loading = false }
        var result: [CatchUpItem] = []
        do {
            let updates = try await model.api.shelfUpdates(ids: following.compactMap { Int($0.id) })
            for media in updates {
                let anime = media.anime
                let watched = model.aniList.progress(for: anime.id, library: library)
                let released = media.nextAiringEpisode.map { max(0, $0.episode - 1) } ?? (media.status == "FINISHED" ? (media.episodes ?? 0) : 0)
                if released > watched || media.nextAiringEpisode != nil {
                    result.append(CatchUpItem(anime: anime, released: released, watched: watched,
                        nextAiring: media.nextAiringEpisode.map { Date(timeIntervalSince1970: Double($0.airingAt)) }, nextEpisode: media.nextAiringEpisode?.episode))
                }
            }
        } catch { failed = true }
        guard !Task.isCancelled else { return }
        items = result.sorted { $0.remaining == $1.remaining ? ($0.nextAiring ?? .distantFuture) < ($1.nextAiring ?? .distantFuture) : $0.remaining > $1.remaining }
    }
}
