import SwiftUI

@MainActor private func interfaceModel() -> AppModel {
    let defaults = UserDefaults(suiteName: "AnimeBox.InterfacePreview")!
    defaults.removePersistentDomain(forName: "AnimeBox.InterfacePreview")
    let model = AppModel(api: .live, defaults: defaults)
    let rows: [(String, String, LibraryCategory, Int, Int)] = [
        ("154587", "Frieren: Beyond Journey’s End", .watchingNow, 16, 95),
        ("21", "One Piece", .watchingNow, 1088, 88),
        ("16498", "Attack on Titan", .watched, 25, 90),
        ("1735", "Naruto Shippuden", .paused, 122, 80),
        ("21507", "Mob Psycho 100", .watchLater, 0, 0),
        ("101922", "Demon Slayer", .rewatching, 3, 85),
        ("20605", "Tokyo Ghoul", .dropped, 5, 55)
    ]
    for (id, name, status, progress, score) in rows {
        var anime = Anime(id: id, name: name)
        anime.year = id == "154587" ? "2023" : "2016"
        anime.format = "TV"; anime.genres = ["Adventure", "Fantasy"]; anime.airingStatus = "FINISHED"
        anime.totalEpisodes = id == "154587" ? 28 : (id == "21" ? nil : 26)
        model.library.setCategory(status, for: anime)
        model.library.setProgress(progress, for: anime)
        var details = ListEntryDetails(); details.score = score
        details.notes = id == "154587" ? "Pick up this weekend" : ""
        details.customLists = id == "154587" ? ["Weekend watch"] : []
        model.library.updateDetails(details, for: anime)
        if id == "154587" { model.library.toggleFavorite(anime) }
    }
    return model
}

struct InterfaceFixture: View {
    @StateObject private var model = interfaceModel()
    var body: some View {
        TabView {
            LibraryView(store: model.library, isActive: true).tabItem { Label("Library", systemImage: "rectangle.stack.fill") }
            ProfileView().tabItem { Label("Settings", systemImage: "gearshape.fill") }
        }.environmentObject(model).tint(CloudTheme.amber).preferredColorScheme(.dark)
    }
}
