import SwiftUI

struct LibraryEntryEditor: View {
    @Environment(\.dismiss) private var dismiss
    let anime: Anime
    @ObservedObject var store: LibraryStore
    @State private var category: LibraryCategory
    @State private var progress: Int
    @State private var details: ListEntryDetails
    @State private var favorite: Bool
    @State private var newList = ""

    init(anime: Anime, store: LibraryStore) {
        self.anime = anime; self.store = store
        let saved = store.category(for: anime)
        _category = State(initialValue: saved == .favorites ? .watchLater : (saved ?? .watchLater))
        _progress = State(initialValue: store.highestWatchedEpisode(forAnimeID: anime.id) ?? 0)
        _details = State(initialValue: store.entryDetails[anime.id] ?? .init())
        _favorite = State(initialValue: store.isFavorite(anime))
    }

    var body: some View {
        NavigationStack {
            ZStack {
                CloudTheme.ink.ignoresSafeArea()
                Form {
                    Section {
                        HStack(spacing: 14) {
                            RemoteArtwork(url: anime.imageURL).frame(width: 50, height: 70).clipShape(RoundedRectangle(cornerRadius: 9))
                            VStack(alignment: .leading, spacing: 5) {
                                Text(anime.name).font(.headline)
                                Text(anime.subtitle).font(.caption).foregroundStyle(CloudTheme.muted)
                            }
                        }.padding(.vertical, 5)
                    }
                    Section("Tracking") {
                        Picker("Status", selection: $category) {
                            ForEach(LibraryCategory.trackingCases) { Text($0.title).tag($0) }
                        }
                        Stepper(value: $progress, in: 0...max(anime.totalEpisodes ?? 10_000, progress)) {
                            LabeledContent("Episode progress", value: anime.totalEpisodes.map { "\(progress) / \($0)" } ?? String(progress))
                        }
                        Toggle("Favorite", isOn: $favorite)
                        Stepper("Rewatches · \(details.repeatCount)", value: $details.repeatCount, in: 0...1_000)
                    }
                    Section {
                        Stepper("My score · \(details.score == 0 ? "Not scored" : "\(details.score) / 100")", value: $details.score, in: 0...100)
                        if details.score > 0 { Slider(value: Binding(get: { Double(details.score) }, set: { details.score = Int($0) }), in: 0...100, step: 1).accessibilityLabel("My score") }
                    } header: { Text("Score") } footer: { Text("Uses AniList’s 100-point scale for consistent syncing and sorting. Zero leaves the entry unscored.") }
                    Section("Personal notes") {
                        TextEditor(text: $details.notes).frame(minHeight: 120).accessibilityLabel("Personal notes")
                    }
                    Section {
                        ForEach(listNames, id: \.self) { name in
                            Toggle(name, isOn: Binding(get: { details.customLists.contains(name) }, set: { selected in
                                if selected { details.customLists.append(name) } else { details.customLists.removeAll { $0 == name } }
                            }))
                        }
                        HStack {
                            TextField("New custom list", text: $newList).onSubmit(addList)
                            Button(action: addList) { Image(systemName: "plus.circle.fill").frame(minWidth: 44, minHeight: 44) }
                                .disabled(newList.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).accessibilityLabel("Add custom list")
                        }
                    } header: { Text("Custom lists") } footer: { Text("An anime can belong to several custom lists while keeping its tracking status.") }
                    Section("Dates") {
                        dateField("Started", value: $details.startedAt)
                        dateField("Finished", value: $details.completedAt)
                    }
                    Section("More") {
                        Stepper("Priority · \(details.priority)", value: $details.priority, in: 0...5)
                        Toggle("Private entry", isOn: $details.isPrivate)
                        Toggle("Hide from status lists", isOn: $details.hiddenFromStatusLists)
                    }
                }
                .scrollContentBackground(.hidden).tint(CloudTheme.amber)
                .frame(maxWidth: 760).frame(maxWidth: .infinity)
            }
            .navigationTitle("Edit entry").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).fontWeight(.semibold) }
            }
        }
        .preferredColorScheme(.dark)
        .onChange(of: category) { old, value in if value == .rewatching && old != .rewatching { progress = 0 } }
    }
    private var listNames: [String] { Array(Set(store.customListNames + details.customLists)).sorted() }
    private func addList() {
        let name = newList.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        if !details.customLists.contains(name) { details.customLists.append(name) }
        newList = ""
    }
    private func dateField(_ title: String, value: Binding<ListDate>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(title, isOn: Binding(get: { value.wrappedValue.year != nil }, set: { enabled in value.wrappedValue = enabled ? ListDate(Date()) : .init() }))
            if let date = value.wrappedValue.date {
                DatePicker(title, selection: Binding(get: { date }, set: { value.wrappedValue = ListDate($0) }), displayedComponents: .date)
                    .labelsHidden().accessibilityLabel(title + " date")
            }
        }
    }
    private func save() {
        if favorite != store.isFavorite(anime) { store.toggleFavorite(anime) }
        if store.category(for: anime) != category { store.setCategory(category, for: anime) }
        if progress != (store.highestWatchedEpisode(forAnimeID: anime.id) ?? 0) { store.setProgress(progress, for: anime) }
        store.updateDetails(details, for: anime)
        dismiss()
    }
}
