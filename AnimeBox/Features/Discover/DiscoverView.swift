import SwiftUI

struct DiscoverView: View {
    @EnvironmentObject private var model: AppModel
    @State private var query = ""
    @State private var selectedStatus = "All"
    @State private var items: [Anime] = []
    @State private var page = 0
    @State private var hasNext = true
    @State private var loading = false
    @State private var error: String?
    @State private var generation = UUID()

    var body: some View {
        NavigationStack {
            ZStack {
                CloudBackground()
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        statusPicker
                        if loading && items.isEmpty {
                            ProgressView("Gathering anime…").frame(maxWidth: .infinity).padding(.top, 100)
                        } else if let error {
                            Text(error).foregroundStyle(CloudTheme.muted)
                            Button("Try again") { Task { await load(reset: items.isEmpty) } }.frame(minHeight: 44)
                        } else if filtered.isEmpty {
                            EmptyCloud(title: "No anime found", detail: "Try a title, or a different status.", systemImage: "magnifyingglass").frame(height: 360)
                        }
                        PosterGrid {
                            ForEach(filtered) { anime in
                                NavigationLink(value: anime) { PosterView(anime: anime) }
                                    .buttonStyle(.plain).libraryQuickAdd(anime: anime, store: model.library)
                            }
                        }
                        if hasNext && !items.isEmpty {
                            Button { Task { await load(reset: false) } } label: {
                                if loading { ProgressView() } else { Text("Load more") }
                            }.frame(maxWidth: .infinity, minHeight: 48).disabled(loading)
                        }
                    }.padding(.horizontal, 18).padding(.bottom, 110)
                }.refreshable { await load(reset: true) }
            }
            .navigationTitle("Discover")
            .toolbar { ToolbarItem(placement: .topBarTrailing) {
                NavigationLink { ScheduleView() } label: { Label("Weekly schedule", systemImage: "calendar") }
            } }
            .searchable(text: $query, prompt: "Search AniList")
            .task(id: query) {
                generation = UUID(); loading = false
                do { try await Task.sleep(for: .milliseconds(query.isEmpty ? 0 : 350)); try Task.checkCancellation(); await load(reset: true) }
                catch { }
            }
            .navigationDestination(for: Anime.self) { AnimeDetailView(anime: $0, library: model.library) }
        }
    }

    private func load(reset: Bool) async {
        guard !loading else { return }
        let token = generation; let search = query
        loading = true; error = nil
        defer { if token == generation { loading = false } }
        do {
            let result = try await model.api.discover(page: reset ? 1 : page + 1, search: search)
            guard token == generation, !Task.isCancelled else { return }
            let combined = (reset ? [] : items) + result.items
            var seen: Set<String> = []
            items = combined.filter { seen.insert($0.id).inserted }
            page = reset ? 1 : page + 1; hasNext = result.hasNext
            model.library.hydrate(with: items)
        } catch is CancellationError { }
        catch { if token == generation { self.error = "AniList could not be reached. Pull to retry." } }
    }
    private var filtered: [Anime] {
        items.filter { selectedStatus == "All" || (selectedStatus == "Completed" ? $0.isCompleted : $0.status == "Ongoing") }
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
