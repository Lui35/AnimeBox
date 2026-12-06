import SwiftUI

struct DiscoverView: View {
    @EnvironmentObject private var model: AppModel
    @State private var query = ""
    @State private var selectedStatus = "All"
    @StateObject private var search = DiscoverSearch()

    var body: some View {
        NavigationStack {
            ZStack {
                CloudBackground()
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        statusPicker
                        if search.loading && search.items.isEmpty {
                            ProgressView("Gathering anime…").frame(maxWidth: .infinity).padding(.top, 100)
                        } else if let error = search.error {
                            Text(error).foregroundStyle(CloudTheme.muted)
                            Button("Try again") { Task { await retry() } }.frame(minHeight: 44)
                        } else if filtered.isEmpty {
                            EmptyCloud(title: "No anime found", detail: "Try a title, or a different status.", systemImage: "magnifyingglass").frame(height: 360)
                        }
                        PosterGrid {
                            ForEach(filtered) { anime in
                                NavigationLink(value: anime) { PosterView(anime: anime) }
                                    .buttonStyle(.plain).libraryQuickAdd(anime: anime, store: model.library)
                            }
                        }
                        if search.hasNext && !search.items.isEmpty {
                            Button { Task { await search.loadMore(api: model.api); model.library.hydrate(with: search.items) } } label: {
                                if search.loading { ProgressView() } else { Text("Load more") }
                            }.frame(maxWidth: .infinity, minHeight: 48).disabled(search.loading)
                        }
                    }.padding(.horizontal, 18).padding(.bottom, 110)
                }.refreshable { await refresh() }
            }
            .navigationTitle("Discover")
            .toolbar { ToolbarItem(placement: .topBarTrailing) {
                NavigationLink { ScheduleView() } label: { Label("Weekly schedule", systemImage: "calendar") }
            } }
            .searchable(text: $query, prompt: "Search AniList")
            .task(id: query) {
                await search.search(query, api: model.api)
                model.library.hydrate(with: search.items)
            }
            .navigationDestination(for: Anime.self) { AnimeDetailView(anime: $0, library: model.library) }
        }
    }

    private func refresh() async {
        await search.search(query, api: model.api, debounce: false)
        model.library.hydrate(with: search.items)
    }
    private func retry() async {
        if search.items.isEmpty { await refresh() }
        else { await search.loadMore(api: model.api) }
    }
    private var filtered: [Anime] {
        search.items.filter { selectedStatus == "All" || (selectedStatus == "Completed" ? $0.isCompleted : $0.status == "Ongoing") }
    }
    private var statusPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 9) {
            ForEach(["All", "Ongoing", "Completed"], id: \.self) { status in
                Button(status) { selectedStatus = status }.font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 15).frame(minHeight: 44)
                    .background(selectedStatus == status ? AnyShapeStyle(CloudTheme.heroGradient) : AnyShapeStyle(CloudTheme.panel), in: Capsule()).foregroundStyle(.white)
            }
        } }
    }
}
