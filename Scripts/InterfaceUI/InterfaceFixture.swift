import SwiftUI

@MainActor private func interfaceModel() -> AppModel {
    let defaults = UserDefaults(suiteName: "AnimeBox.InterfacePreview")!
    defaults.removePersistentDomain(forName: "AnimeBox.InterfacePreview")
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [InterfaceAPI.self]
    let model = AppModel(api: CatalogAPI(session: URLSession(configuration: configuration)), defaults: defaults)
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
            HomeView(library: model.library).tabItem { Label("Home", systemImage: "house") }
            EpisodeRowsPreview(library: model.library, progress: model.playbackProgress).tabItem { Label("Episodes", systemImage: "list.bullet") }
            DiscoverView().tabItem { Label("Discover", systemImage: "magnifyingglass") }
        }.environmentObject(model).tint(CloudTheme.amber).preferredColorScheme(.dark)
    }
}

private struct EpisodeRowsPreview: View {
    @ObservedObject var library: LibraryStore
    @ObservedObject var progress: PlaybackProgressStore
    private let anime = Anime(id: "97940", name: "Black Clover")
    private let episodes = [
        Episode(id: "anilist:97940:1", name: "Episode 1 · " + String(repeating: "A very long episode title ", count: 8), filer: "0"),
        Episode(id: "anilist:97940:2", name: "Episode 2", filer: "0"),
        Episode(id: "anilist:97940:29", name: "Episode 29 · Path", filer: "1")
    ]
    var body: some View {
        NavigationStack {
            ScrollView { VStack(spacing: 12) { ForEach(episodes) { episode in
                EpisodeRow(anime: anime, episode: episode, library: library, progressStore: progress, onOpen: {})
            } }.padding(18) }.background(CloudBackground()).navigationTitle("Episodes")
        }
    }
}

private final class InterfaceAPI: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let payload = requestBody()
        let variables = payload["variables"] as? [String: Any] ?? [:]
        let ids = variables["ids"] as? [Int]
        let id = variables["id"] as? Int ?? 154587
        let titles: [Int: String] = [154587: "Frieren: Beyond Journey’s End", 21: "One Piece", 16498: "Attack on Titan", 1735: "Naruto Shippuden", 21507: "Mob Psycho 100", 101922: "Demon Slayer", 20605: "Tokyo Ghoul", 97940: "Black Clover"]
        func media(_ id: Int) -> [String: Any] {
            ["id": id, "type": "ANIME", "title": ["english": titles[id] ?? "Sample anime"], "episodes": id == 21 ? 1100 : 28,
             "status": "FINISHED", "format": "TV", "genres": ["Adventure"], "startDate": ["year": 2023]]
        }
        let object: [String: Any]
        if request.url?.host == "api.ani.zip" {
            let number = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "anilist_id" }?.value.flatMap(Int.init) ?? id
            object = ["mappings": ["anilist_id": number], "episodes": [:]]
        } else if request.url?.host == "api.jikan.moe" {
            object = ["data": [], "pagination": ["has_next_page": false]]
        } else if (payload["query"] as? String)?.contains("Media(id:") == true {
            object = ["data": ["Media": media(id)]]
        } else {
            let search = (variables["search"] as? String ?? "").lowercased()
            let selected = search.contains("black") ? [97940] : (ids ?? titles.keys.sorted())
            object = ["data": ["Page": ["media": selected.map(media), "pageInfo": ["hasNextPage": false]]]]
        }
        let data = try! JSONSerialization.data(withJSONObject: object)
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data); client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
    private func requestBody() -> [String: Any] {
        var data = request.httpBody
        if data == nil, let stream = request.httpBodyStream {
            stream.open(); defer { stream.close() }
            var result = Data(), bytes = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable { let n = stream.read(&bytes, maxLength: bytes.count); if n <= 0 { break }; result.append(bytes, count: n) }
            data = result
        }
        return data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
    }
}
