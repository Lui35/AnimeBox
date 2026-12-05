import SwiftUI

struct LibraryView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var store: LibraryStore
    let isActive: Bool
    @AppStorage("library.defaultCategory") private var defaultCategory: LibraryCategory = .watchingNow
    @AppStorage("library.sort") private var sortRaw = LibrarySort.title.rawValue
    @AppStorage("library.sortDescending") private var descending = false
    @AppStorage("library.grid") private var showGrid = false
    @State private var selection = LibraryCategory.watchingNow.rawValue
    @State private var query = ""
    @State private var filters = LibraryFilters()
    @State private var showingFilters = false
    @State private var editing: Anime?

    var body: some View {
        NavigationStack {
            ZStack {
                CloudBackground()
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        downloadsLink
                        listPicker
                        HStack {
                            Text("\(items.count) \(items.count == 1 ? "title" : "titles")").font(.subheadline.weight(.semibold))
                            Spacer()
                            Text((LibrarySort(rawValue: sortRaw) ?? .title).title).font(.caption).foregroundStyle(CloudTheme.muted)
                        }
                        if items.isEmpty {
                            EmptyCloud(title: "Your next chapter starts here", detail: filters.isActive || !query.isEmpty ? "No entries match these filters. Try clearing them." : "Save an anime or connect AniList in Settings to bring in your collection.", systemImage: "books.vertical")
                                .frame(minHeight: 300)
                            if filters.isActive || !query.isEmpty { Button("Clear filters") { filters = .init(); query = "" }.frame(maxWidth: .infinity, minHeight: 44) }
                        } else if showGrid {
                            PosterGrid { ForEach(items) { anime in
                                VStack(alignment: .leading, spacing: 8) {
                                    NavigationLink(value: anime) { PosterView(anime: anime) }.buttonStyle(.plain)
                                    HStack {
                                        Text(progressLabel(anime)).font(.caption).foregroundStyle(CloudTheme.muted)
                                        Spacer(minLength: 0)
                                        entryMenu(anime)
                                    }
                                }
                            } }
                        } else {
                            ForEach(items) { anime in shelfRow(anime) }
                        }
                    }
                    .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 110)
                    .frame(maxWidth: 1100).frame(maxWidth: .infinity)
                }
                .refreshable { await model.syncAniListNow() }
            }
            .navigationTitle("Library")
            .searchable(text: $query, prompt: "Search your collection")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    sortMenu
                    Button { showingFilters = true } label: { Image(systemName: filters.isActive ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle") }
                        .accessibilityLabel("Filter library")
                    Menu {
                        Button(showGrid ? "Show list" : "Show grid", systemImage: showGrid ? "list.bullet" : "square.grid.2x2") { showGrid.toggle() }
                        Button("Sync AniList", systemImage: "arrow.triangle.2.circlepath") { Task { await model.syncAniListNow() } }.disabled(model.aniList.isSyncing)
                    } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel("Library options")
                }
            }
            .navigationDestination(for: Anime.self) { AnimeDetailView(anime: $0, library: store) }
            .sheet(item: $editing) { LibraryEntryEditor(anime: $0, store: store) }
            .sheet(isPresented: $showingFilters) { LibraryFilterSheet(filters: $filters, anime: store.favorites) }
            .onChange(of: isActive, initial: true) { _, active in if active { selection = defaultCategory.rawValue } }
        }.tint(CloudTheme.amber)
    }

    private var baseItems: [Anime] {
        store.favorites.filter { anime in
            let text = [anime.name, anime.titleEnglish, anime.titleRomaji, anime.titleNative].compactMap { $0 }.joined(separator: " ")
            return (query.isEmpty || text.localizedCaseInsensitiveContains(query)) && filters.includes(anime, details: store.entryDetails[anime.id] ?? .init())
        }
    }
    private var items: [Anime] {
        let values = baseItems.filter { anime in
            if selection == "all" { return true }
            if selection == LibraryCategory.favorites.rawValue { return store.isFavorite(anime) }
            if selection.hasPrefix("custom:") { return store.entryDetails[anime.id]?.customLists.contains(String(selection.dropFirst(7))) == true }
            return store.category(for: anime)?.rawValue == selection && !(store.entryDetails[anime.id]?.hiddenFromStatusLists ?? false)
        }
        let progress = Dictionary(uniqueKeysWithValues: values.map { ($0.id, model.aniList.progress(for: $0.id, library: store)) })
        return (LibrarySort(rawValue: sortRaw) ?? .title).sorted(values, details: store.entryDetails, categories: store.libraryCategories, progress: progress, descending: descending)
    }
    private var downloadsLink: some View {
        NavigationLink { DownloadsView(downloads: model.downloads) } label: {
            HStack(spacing: 12) {
                Image(systemName: "arrow.down.circle.fill").font(.title2).foregroundStyle(CloudTheme.amber)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Downloads").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    Text("Your episodes, available offline").font(.caption).foregroundStyle(CloudTheme.muted)
                }
                Spacer(); Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(CloudTheme.muted)
            }.padding(16).cloudPanel()
        }.buttonStyle(.plain)
    }
    private var listPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                listButton("All", key: "all", count: baseItems.count)
                ForEach(LibraryCategory.trackingCases) { category in
                    listButton(category.title, key: category.rawValue, count: baseItems.filter { store.category(for: $0) == category && !(store.entryDetails[$0.id]?.hiddenFromStatusLists ?? false) }.count)
                        .contextMenu {
                            Button(category == defaultCategory ? "Default list" : "Make default", systemImage: category == defaultCategory ? "checkmark" : "pin") { defaultCategory = category }.disabled(category == defaultCategory)
                        }
                }
                listButton("Favorites", key: LibraryCategory.favorites.rawValue, count: baseItems.filter { store.isFavorite($0) }.count)
                ForEach(store.customListNames, id: \.self) { name in
                    listButton(name, key: "custom:" + name, count: baseItems.filter { store.entryDetails[$0.id]?.customLists.contains(name) == true }.count)
                }
            }
        }
    }
    private func listButton(_ title: String, key: String, count: Int) -> some View {
        Button { selection = key } label: {
            HStack(spacing: 7) {
                Text(title)
                Text(String(count)).font(.caption2.bold()).opacity(0.7)
            }.font(.subheadline.weight(.semibold)).padding(.horizontal, 13).frame(minHeight: 44)
                .foregroundStyle(selection == key ? CloudTheme.amber : .white.opacity(0.75))
                .background(selection == key ? CloudTheme.amber.opacity(0.14) : CloudTheme.panel, in: RoundedRectangle(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).stroke(selection == key ? CloudTheme.amber.opacity(0.45) : .clear, lineWidth: 1) }
        }.buttonStyle(.plain).accessibilityAddTraits(selection == key ? .isSelected : [])
    }
    private var sortMenu: some View {
        Menu {
            Picker("Sort by", selection: $sortRaw) { ForEach(LibrarySort.allCases) { Text($0.title).tag($0.rawValue) } }
            Toggle("Descending", isOn: $descending)
        } label: { Image(systemName: "arrow.up.arrow.down") }.accessibilityLabel("Sort library")
    }
    private func progressLabel(_ anime: Anime) -> String {
        let n = model.aniList.progress(for: anime.id, library: store)
        return anime.totalEpisodes.map { "\(n) / \($0) episodes" } ?? "\(n) episodes"
    }
    private func shelfRow(_ anime: Anime) -> some View {
        let details = store.entryDetails[anime.id] ?? .init()
        return HStack(spacing: 8) {
            NavigationLink(value: anime) {
                HStack(alignment: .top, spacing: 13) {
                    RemoteArtwork(url: anime.imageURL).frame(width: 62, height: 88).clipShape(RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 7) {
                        Text(anime.name).font(.subheadline.weight(.semibold)).foregroundStyle(.white).multilineTextAlignment(.leading).lineLimit(3)
                        Text([anime.format?.replacingOccurrences(of: "_", with: " "), anime.year].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(CloudTheme.muted)
                        Text(progressLabel(anime)).font(.caption.weight(.medium)).foregroundStyle(CloudTheme.cyan)
                        HStack(spacing: 9) {
                            if details.score > 0 { Label("\(details.score)", systemImage: "star.fill").foregroundStyle(CloudTheme.amber) }
                            if store.isFavorite(anime) { Image(systemName: "heart.fill").foregroundStyle(CloudTheme.coral).accessibilityLabel("Favorite") }
                            if details.repeatCount > 0 { Label(String(details.repeatCount), systemImage: "arrow.clockwise") }
                            if !details.notes.isEmpty { Image(systemName: "note.text").accessibilityLabel("Has notes") }
                            if details.isPrivate { Image(systemName: "lock.fill").accessibilityLabel("Private entry") }
                        }.font(.caption2).foregroundStyle(CloudTheme.muted)
                    }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            entryMenu(anime)
        }.padding(12).cloudPanel()
    }
    private func entryMenu(_ anime: Anime) -> some View {
        Menu {
            Button("Edit entry", systemImage: "slider.horizontal.3") { editing = anime }
            LibraryCategoryActions(anime: anime, store: store)
        } label: { Image(systemName: "ellipsis").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()) }
            .accessibilityLabel("Edit \(anime.name)")
    }
}

private struct LibraryFilterSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var filters: LibraryFilters
    let anime: [Anime]
    var body: some View {
        NavigationStack {
            Form {
                Section("Series") {
                    Picker("Format", selection: $filters.format) {
                        Text("All").tag("All")
                        ForEach(Array(Set(anime.compactMap(\.format))).sorted(), id: \.self) { Text($0.replacingOccurrences(of: "_", with: " ")).tag($0) }
                    }
                    Picker("Year", selection: $filters.year) {
                        Text("All").tag("All")
                        ForEach(Array(Set(anime.compactMap(\.year))).sorted(by: >), id: \.self) { Text($0).tag($0) }
                    }
                    Picker("Genre", selection: $filters.genre) {
                        Text("All").tag("All")
                        ForEach(Array(Set(anime.flatMap { $0.genres ?? [] })).sorted(), id: \.self) { Text($0).tag($0) }
                    }
                    Picker("Airing status", selection: $filters.airingStatus) {
                        Text("All").tag("All")
                        ForEach(["RELEASING", "FINISHED", "NOT_YET_RELEASED", "CANCELLED", "HIATUS"], id: \.self) { Text($0.replacingOccurrences(of: "_", with: " ").capitalized).tag($0) }
                    }
                }
                Section("My rating") { Stepper("Minimum score · \(filters.minimumScore) / 100", value: $filters.minimumScore, in: 0...100) }
                Section { Button("Reset filters") { filters = .init() } }
            }.tint(CloudTheme.amber).navigationTitle("Filter library").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }.preferredColorScheme(.dark)
    }
}
