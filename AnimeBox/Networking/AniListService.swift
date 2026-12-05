import AuthenticationServices
import Combine
import Foundation
import Security
import UIKit

enum AniListStatus: String, Codable, CaseIterable, Sendable {
    case current = "CURRENT"
    case planning = "PLANNING"
    case completed = "COMPLETED"
    case paused = "PAUSED"
    case dropped = "DROPPED"
    case repeating = "REPEATING"

    var libraryCategory: LibraryCategory? {
        switch self {
        case .current: .watchingNow
        case .repeating: .rewatching
        case .planning: .watchLater
        case .paused: .paused
        case .completed: .watched
        case .dropped: .dropped
        }
    }
}

extension LibraryCategory {
    var aniListStatus: AniListStatus? {
        switch self {
        case .watchingNow: .current
        case .watchLater: .planning
        case .watched: .completed
        case .favorites: nil
        case .paused: .paused
        case .dropped: .dropped
        case .rewatching: .repeating
        }
    }
}

struct AniListAccount: Codable, Hashable, Sendable {
    var id: Int
    var name: String
    struct ListOptions: Codable, Hashable, Sendable {
        struct AnimeOptions: Codable, Hashable, Sendable { var customLists: [String]? }
        var animeList: AnimeOptions?
    }
    var mediaListOptions: ListOptions? = nil
}

struct AniListMediaTitle: Codable, Hashable, Sendable {
    var romaji: String?
    var english: String?
    var native: String?

    var values: [String] { [romaji, english, native].compactMap { $0 } }
}

struct AniListFuzzyDate: Codable, Hashable, Sendable {
    var year: Int?
}

struct AniListMedia: Codable, Identifiable, Hashable, Sendable {
    var id: Int
    var idMal: Int?
    var title: AniListMediaTitle
    var startDate: AniListFuzzyDate?
    struct Cover: Codable, Hashable, Sendable { var large: String? }
    var coverImage: Cover? = nil
    var status: String? = nil
    var episodes: Int? = nil
    var format: String? = nil
    var genres: [String]? = nil
    var popularity: Int? = nil
    var isFavourite: Bool? = nil
    var anime: Anime {
        var value = Anime(id: String(id), name: title.english ?? title.romaji ?? title.native ?? "Anime #\(id)",
            image: coverImage?.large, status: status == "FINISHED" ? "Completed" : (status == "RELEASING" ? "Ongoing" : nil),
            year: startDate?.year.map(String.init))
        value.titleEnglish = title.english; value.titleRomaji = title.romaji; value.titleNative = title.native
        value.totalEpisodes = episodes; value.format = format; value.genres = genres; value.popularity = popularity; value.airingStatus = status
        return value
    }
}

struct AniListEntry: Codable, Hashable, Sendable {
    var id: Int
    var mediaId: Int
    var status: AniListStatus?
    var progress: Int?
    var media: AniListMedia
    var score100: Double? = nil
    var repeatCount: Int? = nil
    var priority: Int? = nil
    var notes: String? = nil
    var isPrivate: Bool? = nil
    var hiddenFromStatusLists: Bool? = nil
    var customLists: ListLabels? = nil
    var startedAt: ListDate? = nil
    var completedAt: ListDate? = nil
    var createdAt: Int? = nil
    var updatedAt: Int? = nil

    var details: ListEntryDetails {
        var value = ListEntryDetails()
        value.score = min(100, max(0, Int((score100 ?? 0).rounded())))
        value.notes = notes ?? ""; value.repeatCount = repeatCount ?? 0; value.priority = priority ?? 0
        value.isPrivate = isPrivate ?? false; value.hiddenFromStatusLists = hiddenFromStatusLists ?? false
        value.customLists = customLists?.names ?? []; value.startedAt = startedAt ?? .init(); value.completedAt = completedAt ?? .init()
        value.createdAt = createdAt; value.updatedAt = updatedAt
        return value
    }
}

struct ListLabels: Codable, Hashable, Sendable {
    var names: [String]
    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        if let map = try? value.decode([String: Bool].self) { names = map.filter(\.value).map(\.key).sorted() }
        else { names = try value.decode([String].self) }
    }
    func encode(to encoder: Encoder) throws { var value = encoder.singleValueContainer(); try value.encode(names) }
}

struct AniListClient: Sendable {
    private let session: URLSession
    private let endpoint = URL(string: "https://graphql.anilist.co")!

    init(session: URLSession = .shared) {
        self.session = session
    }

    func viewer(token: String) async throws -> AniListAccount {
        struct DataShape: Decodable { var Viewer: AniListAccount }
        let result: DataShape = try await request(
            query: "query { Viewer { id name mediaListOptions { animeList { customLists } } } }",
            variables: [:],
            token: token
        )
        return result.Viewer
    }

    func mediaList(userID: Int, token: String) async throws -> [AniListEntry] {
        struct DataShape: Decodable {
            struct Collection: Decodable {
                struct List: Decodable { var entries: [AniListEntry] }
                var lists: [List]?
            }
            var MediaListCollection: Collection
        }
        let query = """
        query ($userId: Int!) {
          MediaListCollection(userId: $userId, type: ANIME) {
            lists {
              entries {
                id mediaId status progress score100: score(format: POINT_100) repeatCount: repeat priority notes
                isPrivate: private hiddenFromStatusLists customLists startedAt { year month day } completedAt { year month day } createdAt updatedAt
                media { id idMal title { romaji english native } startDate { year } coverImage { large } status episodes format genres popularity isFavourite }
              }
            }
          }
        }
        """
        let result: DataShape = try await request(query: query, variables: ["userId": userID], token: token)
        var unique: [Int: AniListEntry] = [:]
        for entry in result.MediaListCollection.lists?.flatMap(\.entries) ?? [] {
            if let current = unique[entry.mediaId] {
                var merged = current
                if (entry.progress ?? 0) > (current.progress ?? 0) { merged.progress = entry.progress }
                if merged.status == nil { merged.status = entry.status }
                unique[entry.mediaId] = merged
            } else {
                unique[entry.mediaId] = entry
            }
        }
        return Array(unique.values)
    }

    func search(title: String, token: String) async throws -> [AniListMedia] {
        struct DataShape: Decodable {
            struct PageShape: Decodable { var media: [AniListMedia] }
            var Page: PageShape
        }
        let query = """
        query ($search: String!) {
          Page(page: 1, perPage: 8) {
            media(search: $search, type: ANIME) {
              id idMal title { romaji english native } startDate { year } coverImage { large } status episodes format genres popularity isFavourite
            }
          }
        }
        """
        let result: DataShape = try await request(query: query, variables: ["search": title], token: token)
        return result.Page.media
    }

    func media(id: Int) async throws -> AniListMedia {
        struct DataShape: Decodable { var Media: AniListMedia }
        let result: DataShape = try await request(
            query: "query ($id: Int!) { Media(id: $id, type: ANIME) { id idMal title { romaji english native } startDate { year } coverImage { large } status episodes format genres popularity isFavourite } }",
            variables: ["id": id], token: "")
        return result.Media
    }

    func save(mediaID: Int, status: AniListStatus, progress: Int?, token: String) async throws {
        struct DataShape: Decodable {
            struct Saved: Decodable { var id: Int }
            var SaveMediaListEntry: Saved
        }
        let query = """
        mutation ($mediaId: Int!, $status: MediaListStatus, $progress: Int) {
          SaveMediaListEntry(mediaId: $mediaId, status: $status, progress: $progress) { id }
        }
        """
        var variables: [String: Any] = ["mediaId": mediaID, "status": status.rawValue]
        if let progress { variables["progress"] = progress }
        let _: DataShape = try await request(query: query, variables: variables, token: token)
    }

    func favorites(token: String) async throws -> [AniListMedia] {
        struct Shape: Decodable {
            struct ViewerShape: Decodable {
                struct Favorites: Decodable {
                    struct Connection: Decodable { struct PageInfo: Decodable { var hasNextPage: Bool }; var nodes: [AniListMedia]; var pageInfo: PageInfo }
                    var anime: Connection
                }
                var favourites: Favorites
            }
            var Viewer: ViewerShape
        }
        var page = 1; var values: [AniListMedia] = []
        while true {
            let result: Shape = try await request(query: """
            query ($page: Int!) { Viewer { favourites { anime(page: $page, perPage: 50) {
              pageInfo { hasNextPage } nodes { id idMal title { romaji english native } startDate { year } coverImage { large } status episodes format genres popularity isFavourite }
            } } } }
            """, variables: ["page": page], token: token)
            values += result.Viewer.favourites.anime.nodes
            guard result.Viewer.favourites.anime.pageInfo.hasNextPage else { return values }
            page += 1
        }
    }

    func createCustomLists(_ names: [String], token: String) async throws {
        struct Shape: Decodable { struct User: Decodable { var id: Int }; var UpdateUser: User }
        let _: Shape = try await request(query: "mutation ($lists: [String]) { UpdateUser(animeListOptions: {customLists: $lists}) { id } }", variables: ["lists": names], token: token)
    }

    func toggleFavorite(mediaID: Int, token: String) async throws {
        struct Shape: Decodable { struct Favorites: Decodable { struct Connection: Decodable { var nodes: [ID] }; struct ID: Decodable { var id: Int }; var anime: Connection }; var ToggleFavourite: Favorites }
        let _: Shape = try await request(query: "mutation ($id: Int!) { ToggleFavourite(animeId: $id) { anime { nodes { id } } } }", variables: ["id": mediaID], token: token)
    }

    func saveEntry(mediaID: Int, current: AniListLocalState, previous: AniListLocalState?, token: String) async throws {
        // Favorite-only changes must not clear the list entry’s notes, dates or ratings.
        guard current.status != nil else { return }
        struct Shape: Decodable { struct Entry: Decodable { var id: Int }; var SaveMediaListEntry: Entry }
        var variables: [String: Any] = ["mediaId": mediaID]
        if current.status != previous?.status, let status = current.status { variables["status"] = status.rawValue }
        if current.progress != previous?.progress, let progress = current.progress { variables["progress"] = progress }
        let d = current.details ?? .init(), old = previous?.details ?? .init()
        if d.score != old.score { variables["scoreRaw"] = d.score }
        if d.notes != old.notes { variables["notes"] = d.notes }
        if d.repeatCount != old.repeatCount { variables["repeat"] = d.repeatCount }
        if d.priority != old.priority { variables["priority"] = d.priority }
        if d.isPrivate != old.isPrivate { variables["private"] = d.isPrivate }
        if d.hiddenFromStatusLists != old.hiddenFromStatusLists { variables["hidden"] = d.hiddenFromStatusLists }
        if d.customLists != old.customLists { variables["customLists"] = d.customLists }
        if d.startedAt != old.startedAt { variables["startedAt"] = d.startedAt.variables }
        if d.completedAt != old.completedAt { variables["completedAt"] = d.completedAt.variables }
        guard variables.count > 1 else { return }
        let _: Shape = try await request(query: """
        mutation ($mediaId: Int!, $status: MediaListStatus, $progress: Int, $scoreRaw: Int, $notes: String, $repeat: Int, $priority: Int, $private: Boolean, $hidden: Boolean, $customLists: [String], $startedAt: FuzzyDateInput, $completedAt: FuzzyDateInput) {
          SaveMediaListEntry(mediaId: $mediaId, status: $status, progress: $progress, scoreRaw: $scoreRaw, notes: $notes, repeat: $repeat, priority: $priority, private: $private, hiddenFromStatusLists: $hidden, customLists: $customLists, startedAt: $startedAt, completedAt: $completedAt) { id }
        }
        """, variables: variables, token: token)
    }

    private func request<T: Decodable>(query: String, variables: [String: Any], token: String) async throws -> T {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if !token.isEmpty { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        request.httpBody = try JSONSerialization.data(withJSONObject: ["query": query, "variables": variables])

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw AniListError.invalidResponse }
        let envelope = try JSONDecoder().decode(GraphQLResponse<T>.self, from: data)
        if let error = envelope.errors?.first { throw AniListError.graphQL(error.message) }
        guard (200..<300).contains(http.statusCode), let value = envelope.data else {
            if http.statusCode == 401 { throw AniListError.expiredSession }
            throw AniListError.server(http.statusCode)
        }
        return value
    }
}

private struct GraphQLResponse<Value: Decodable>: Decodable {
    struct Failure: Decodable { var message: String }
    var data: Value?
    var errors: [Failure]?
}

struct AniListLocalState: Codable, Equatable {
    var status: AniListStatus?
    var progress: Int?
    var details: ListEntryDetails? = nil
    var isFavorite: Bool? = nil

    @MainActor static func capture(_ library: LibraryStore) -> [String: AniListLocalState] {
        var result: [String: AniListLocalState] = [:]
        for id in Set(library.libraryCategories.keys).union(library.watchedAnimeIDs) {
            guard !library.isRemovedFromLibrary(id) else { continue }
            let progress = library.highestWatchedEpisode(forAnimeID: id)
            let status = library.libraryCategories[id]?.aniListStatus ?? (progress == nil ? nil : .current)
            let favorite = library.favoriteAnimeIDs.contains(id) || library.libraryCategories[id] == .favorites
            guard status != nil || favorite else { continue }
            result[id] = AniListLocalState(status: status, progress: progress, details: library.entryDetails[id]?.syncFields, isFavorite: favorite)
        }
        return result
    }

    static func changed(_ current: [String: Self], from baseline: [String: Self]) -> [String: Self] {
        var result = current.filter { key, value in
            guard let old = baseline[key] else { return true }
            return value.status != old.status || value.progress != old.progress
                || (value.details ?? .init()).syncFields != (old.details ?? .init()).syncFields
                || (value.isFavorite ?? false) != (old.isFavorite ?? false)
        }
        for (id, old) in baseline where current[id] == nil && old.isFavorite == true {
            result[id] = AniListLocalState(status: nil, progress: nil, isFavorite: false)
        }
        return result
    }
}

@MainActor
final class AniListSyncManager: ObservableObject {
    @Published private(set) var account: AniListAccount?
    @Published private(set) var isSyncing = false
    @Published private(set) var status = "Not connected"
    @Published var clientID: String {
        didSet { defaults.set(clientID.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.clientIDKey) }
    }

    private(set) var isApplyingRemote = false
    private let client: AniListClient
    private let defaults: UserDefaults
    private let authenticator = AniListAuthenticator()
    private var mappings: [String: Int]
    private var remoteProgress: [String: Int]

    private static let clientIDKey = "anilist.clientID"
    private static let accountKey = "anilist.account"
    private static let mappingsKey = "anilist.mappings"
    private static let progressKey = "anilist.remoteProgress"

    init(client: AniListClient = AniListClient(), defaults: UserDefaults = .standard) {
        self.client = client
        self.defaults = defaults
        clientID = defaults.string(forKey: Self.clientIDKey) ?? ""
        account = defaults.data(forKey: Self.accountKey).flatMap { try? JSONDecoder().decode(AniListAccount.self, from: $0) }
        mappings = defaults.data(forKey: Self.mappingsKey).flatMap { try? JSONDecoder().decode([String: Int].self, from: $0) } ?? [:]
        remoteProgress = defaults.data(forKey: Self.progressKey).flatMap { try? JSONDecoder().decode([String: Int].self, from: $0) } ?? [:]
        if account != nil, AniListTokenStore.load() != nil { status = "Automatic sync is ready" }
        else { account = nil }
    }

    var isConnected: Bool { account != nil && AniListTokenStore.load() != nil }
    var callbackURL: String { "animebox://anilist-auth" }

    func connect(library: LibraryStore, catalog: [Anime]) async throws {
        let trimmedID = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Int(trimmedID) != nil else { throw AniListError.missingClientID }
        status = "Waiting for AniList approval…"
        let token = try await authenticator.authenticate(clientID: trimmedID)
        try AniListTokenStore.save(token)
        do {
            let viewer = try await client.viewer(token: token)
            if account?.id != viewer.id { remoteProgress = [:]; persistMappings() }
            setAccount(viewer)
            try await synchronize(library: library, catalog: catalog, uploadIfDirty: false)
        } catch {
            AniListTokenStore.delete()
            setAccount(nil)
            throw error
        }
    }

    func disconnect() {
        AniListTokenStore.delete()
        remoteProgress = [:]; persistMappings()
        setAccount(nil)
        status = "Not connected"
    }

    var hasPendingChanges: Bool {
        account.map { defaults.bool(forKey: dirtyKey($0.id)) } ?? false
    }

    private func states(_ key: String) -> [String: AniListLocalState] {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([String: AniListLocalState].self, from: $0) } ?? [:]
    }
    private func saveStates(_ value: [String: AniListLocalState], key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }
    private func pendingKey(_ id: Int) -> String { "anilist.pendingStates.\(id)" }
    private func snapshotKey(_ id: Int) -> String { "anilist.localSnapshot.\(id)" }

    func markDirty(library: LibraryStore) {
        guard let account else { return }
        let current = AniListLocalState.capture(library)
        let pending = AniListLocalState.changed(current, from: states(snapshotKey(account.id)))
        saveStates(pending, key: pendingKey(account.id))
        defaults.set(!pending.isEmpty, forKey: dirtyKey(account.id))
        if !pending.isEmpty { status = "Waiting to sync changes" }
    }

    private func recordCleanSnapshot(library: LibraryStore, accountID: Int) {
        var baseline = states(snapshotKey(accountID))
        let pending = states(pendingKey(accountID))
        for (id, value) in AniListLocalState.capture(library) where pending[id] == nil { baseline[id] = value }
        saveStates(baseline, key: snapshotKey(accountID))
    }

    func noteSyncFailure(_ error: Error) {
        status = error is CancellationError
            ? "Sync cancelled"
            : "Sync paused • will retry automatically"
    }

    func synchronize(library: LibraryStore, catalog: [Anime], uploadIfDirty: Bool) async throws {
        guard let token = AniListTokenStore.load(), !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }

        status = "Downloading AniList library…"
        let viewer = try await client.viewer(token: token)
        setAccount(viewer)
        let entries = try await client.mediaList(userID: viewer.id, token: token)
        let remoteFavorites = try await client.favorites(token: token)
        let remoteFavoriteIDs = Set(remoteFavorites.map { String($0.id) })
        let candidates = deduplicated(catalog + library.favorites + library.recentAnime + entries.map { $0.media.anime } + remoteFavorites.map(\.anime))
        for entry in entries { mappings[String(entry.mediaId)] = entry.mediaId }

        let pendingIDs = Set(states(pendingKey(viewer.id)).keys)
        isApplyingRemote = true
        library.mergeCustomListNames(viewer.mediaListOptions?.animeList?.customLists ?? [])
        let imported = entries.compactMap { entry -> (Anime, LibraryCategory)? in
            guard let category = entry.status?.libraryCategory,
                  let animeID = mappings.first(where: { $0.value == entry.mediaId })?.key,
                  let anime = candidates.first(where: { $0.id == animeID }) else { return nil }
            if let progress = entry.progress {
                remoteProgress[animeID] = max(0, progress)
                if !pendingIDs.contains(animeID), defaults.bool(forKey: baselineKey(viewer.id)) || (category == .rewatching && library.category(for: anime) != .rewatching) {
                    library.setProgress(progress, for: anime)
                }
                if progress > 0 && !pendingIDs.contains(animeID) {
                    let episodes = (1...progress).map { Episode(id: EpisodeKey(mediaID: entry.mediaId, number: $0).description, name: "Episode \($0)") }
                    library.mergeAniListProgress(progress, anime: anime, episodes: episodes)
                }
            }
            return (anime, category)
        }
        library.mergeAniListCategories(imported, replaceExisting: true, preserving: pendingIDs)
        library.mergeEntryDetails(Dictionary(entries.map { (String($0.mediaId), $0.details) }, uniquingKeysWith: { first, _ in first }), preserving: pendingIDs)
        library.mergeRemoteFavorites(remoteFavorites.map(\.anime), preserving: pendingIDs, replace: defaults.bool(forKey: baselineKey(viewer.id)))
        isApplyingRemote = false
        persistMappings()

        let baseline = baselineKey(viewer.id)
        guard defaults.bool(forKey: baseline) else {
            defaults.set(true, forKey: baseline)
            saveStates(AniListLocalState.capture(library), key: snapshotKey(viewer.id))
            saveStates([:], key: pendingKey(viewer.id))
            defaults.set(false, forKey: dirtyKey(viewer.id))
            status = "AniList restored • uploads begin after your next change"
            return
        }

        recordCleanSnapshot(library: library, accountID: viewer.id)
        guard uploadIfDirty, defaults.bool(forKey: dirtyKey(viewer.id)) else {
            status = "Synced just now"
            return
        }

        let pending = states(pendingKey(viewer.id))
        let baselineStates = states(snapshotKey(viewer.id))
        status = "Uploading AnimeBox progress…"
        let remoteLists = viewer.mediaListOptions?.animeList?.customLists ?? []
        let desiredLists = Array(Set(remoteLists + pending.values.flatMap { $0.details?.customLists ?? [] })).sorted()
        if Set(desiredLists) != Set(remoteLists) { try await client.createCustomLists(desiredLists, token: token) }
        for (id, value) in pending.sorted(by: { $0.key < $1.key }) {
            guard let mediaID = Int(id) else { continue }
            let changedProgress = value.progress != baselineStates[id]?.progress ? value.progress : nil
            try await client.saveEntry(mediaID: mediaID, current: value, previous: baselineStates[id], token: token)
            if let favorite = value.isFavorite, favorite != remoteFavoriteIDs.contains(id) { try await client.toggleFavorite(mediaID: mediaID, token: token) }
            guard account?.id == viewer.id, AniListTokenStore.load() == token else { return }
            if let changedProgress { remoteProgress[id] = changedProgress }
            var remaining = states(pendingKey(viewer.id))
            if remaining[id] == value {
                remaining[id] = nil
                saveStates(remaining, key: pendingKey(viewer.id))
                var baseline = states(snapshotKey(viewer.id)); baseline[id] = value
                saveStates(baseline, key: snapshotKey(viewer.id))
            }
        }
        defaults.set(!states(pendingKey(viewer.id)).isEmpty, forKey: dirtyKey(viewer.id))
        status = hasPendingChanges ? "Waiting to sync changes" : "Synced just now"
        persistMappings()
    }

    func progress(for animeID: String, library: LibraryStore) -> Int {
        library.highestWatchedEpisode(forAnimeID: animeID) ?? (isConnected ? (remoteProgress[animeID] ?? 0) : 0)
    }

    func applyRemoteProgress(to anime: Anime, episodes: [Episode], library: LibraryStore) {
        isApplyingRemote = true
        library.mergeAniListProgress(remoteProgress[anime.id] ?? 0, anime: anime, episodes: episodes)
        isApplyingRemote = false
        if let account { recordCleanSnapshot(library: library, accountID: account.id) }
    }

    func linkedMediaID(for animeID: String) -> Int? { Int(animeID) }

    nonisolated static func normalizedTitle(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
            .unicodeScalars
            .filter { CharacterSet.alphanumerics.contains($0) }
            .map(String.init)
            .joined()
            .lowercased()
    }

    private func deduplicated(_ values: [Anime]) -> [Anime] {
        Array(Dictionary(values.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }).values)
    }

    private func setAccount(_ newValue: AniListAccount?) {
        account = newValue
        if let newValue { defaults.set(try? JSONEncoder().encode(newValue), forKey: Self.accountKey) }
        else { defaults.removeObject(forKey: Self.accountKey) }
    }

    private func persistMappings() {
        defaults.set(try? JSONEncoder().encode(mappings), forKey: Self.mappingsKey)
        defaults.set(try? JSONEncoder().encode(remoteProgress), forKey: Self.progressKey)
    }

    private func baselineKey(_ userID: Int) -> String { "anilist.baseline.\(userID)" }
    private func dirtyKey(_ userID: Int) -> String { "anilist.dirty.\(userID)" }
}

@MainActor
private final class AniListAuthenticator: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?

    func authenticate(clientID: String) async throws -> String {
        let state = UUID().uuidString
        var components = URLComponents(string: "https://anilist.co/api/v2/oauth/authorize")!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "response_type", value: "token"),
            URLQueryItem(name: "state", value: state)
        ]
        return try await withCheckedThrowingContinuation { continuation in
            let authentication = ASWebAuthenticationSession(url: components.url!, callbackURLScheme: "animebox") { [weak self] url, error in
                self?.session = nil
                if let error { continuation.resume(throwing: error); return }
                guard url?.scheme == "animebox", url?.host == "anilist-auth",
                      let fragment = url?.fragment,
                      let values = URLComponents(string: "?\(fragment)")?.queryItems,
                      values.first(where: { $0.name == "state" })?.value == state,
                      let token = values.first(where: { $0.name == "access_token" })?.value,
                      !token.isEmpty else {
                    continuation.resume(throwing: AniListError.missingToken)
                    return
                }
                continuation.resume(returning: token)
            }
            authentication.presentationContextProvider = self
            authentication.prefersEphemeralWebBrowserSession = false
            session = authentication
            guard authentication.start() else {
                session = nil
                continuation.resume(throwing: AniListError.couldNotStartAuthentication)
                return
            }
        }
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? ASPresentationAnchor()
    }
}

private enum AniListTokenStore {
    private static let service = "com.alilui.animebox.anilist"
    private static let account = "oauth-token"

    static func save(_ token: String) throws {
        delete()
        let result = SecItemAdd([
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecValueData: Data(token.utf8)
        ] as CFDictionary, nil)
        guard result == errSecSuccess else { throw AniListError.keychain(result) }
    }

    static func load() -> String? {
        var item: CFTypeRef?
        let result = SecItemCopyMatching([
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne
        ] as CFDictionary, &item)
        guard result == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete() {
        SecItemDelete([
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account
        ] as CFDictionary)
    }
}

enum AniListError: LocalizedError {
    case missingClientID
    case missingToken
    case couldNotStartAuthentication
    case invalidResponse
    case expiredSession
    case server(Int)
    case graphQL(String)
    case keychain(OSStatus)

    var errorDescription: String? {
        switch self {
        case .missingClientID: "Enter the numeric client ID from your AniList developer application."
        case .missingToken: "AniList approved the connection but did not return an access token."
        case .couldNotStartAuthentication: "The AniList sign-in window could not be opened."
        case .invalidResponse: "AniList returned an invalid response."
        case .expiredSession: "Your AniList authorization expired. Disconnect and connect again."
        case .server(let code): "AniList returned server error \(code)."
        case .graphQL(let message): "AniList: \(message)"
        case .keychain: "The AniList authorization could not be saved securely on this device."
        }
    }
}
