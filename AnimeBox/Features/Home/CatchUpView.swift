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
        NavigationLink {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if loading && items.isEmpty { ProgressView("Checking your series…") }
                    if items.isEmpty { emptyState }
                    ForEach(items) { item in catchUpRow(item) }
                }.padding(20)
            }
            .background(CloudBackground())
            .navigationTitle("Daily catch-up")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
            .refreshable { await refresh() }
            .navigationDestination(for: Anime.self) { AnimeDetailView(anime: $0, library: library) }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "calendar.badge.clock").font(.title2).foregroundStyle(CloudTheme.amber)
                    .frame(width: 38, height: 38).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Daily catch-up").font(.headline).foregroundStyle(.white)
                    Text(summary).font(.caption).foregroundStyle(CloudTheme.muted).lineLimit(2)
                }
                Spacer(minLength: 8)
                if loading { ProgressView().controlSize(.small) }
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(CloudTheme.muted).accessibilityHidden(true)
            }.padding(16).frame(minHeight: 44).cloudPanel()
        }.buttonStyle(.plain).accessibilityIdentifier("daily-catch-up").padding(.horizontal, 20)
        .task(id: following.map(\.id).joined(separator: ",") + ":\(revision):\(model.refreshRevision)") { await refresh() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in revision += 1 }
        .onReceive(library.seenStatusChanged.debounce(for: .milliseconds(250), scheduler: RunLoop.main)) { _ in
            // Watched changes do not require another airing request.
            for i in items.indices { items[i].watched = model.aniList.progress(for: items[i].anime.id, library: library) }
            items.removeAll { $0.remaining == 0 && $0.nextAiring == nil }
        }
    }
    private var summary: String {
        if following.isEmpty { return "Your watching shelf, in one place" }
        if loading && items.isEmpty { return "Checking your series…" }
        if failed && items.isEmpty { return "Tap to retry your shelf" }
        let remaining = items.reduce(0) { $0 + $1.remaining }
        return remaining > 0 ? "\(remaining) unwatched episodes · \(items.filter { $0.remaining > 0 }.count) series" : "You’re caught up · See upcoming airings"
    }
    @ViewBuilder private var emptyState: some View {
        if following.isEmpty {
            EmptyCloud(title: "Follow your next story", detail: "Add a series to Watching or Rewatching in Library.", systemImage: "calendar")
        } else if failed {
            EmptyCloud(title: "Could not refresh your shelf", detail: "Pull to try again. Your downloads and saved progress are available in Library.", systemImage: "wifi.exclamationmark")
        } else if !loading {
            EmptyCloud(title: "You’re caught up", detail: "Check back after the next airing.", systemImage: "checkmark.circle")
        }
    }
    private func catchUpRow(_ item: CatchUpItem) -> some View {
        NavigationLink(value: item.anime) {
            HStack(spacing: 14) {
                RemoteArtwork(url: item.anime.imageURL).frame(width: 54, height: 76).clipShape(RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 6) {
                    Text(item.anime.name).font(.headline).foregroundStyle(.white).lineLimit(2)
                    if item.remaining > 0 { Text("\(item.remaining) to catch up · \(item.watched)/\(item.released) watched").font(.caption).foregroundStyle(CloudTheme.cyan) }
                    if let date = item.nextAiring {
                        Text("Episode \(item.nextEpisode ?? (item.released + 1)) · \(date.formatted(date: .abbreviated, time: .shortened))").font(.caption).foregroundStyle(CloudTheme.muted)
                    }
                }
                Spacer(minLength: 0); Image(systemName: "chevron.right").foregroundStyle(CloudTheme.muted)
            }.padding(12).cloudPanel()
        }.buttonStyle(.plain)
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
        } catch { if !Task.isCancelled { failed = true }; return }
        guard !Task.isCancelled else { return }
        items = result.sorted { $0.remaining == $1.remaining ? ($0.nextAiring ?? .distantFuture) < ($1.nextAiring ?? .distantFuture) : $0.remaining > $1.remaining }
    }
}
