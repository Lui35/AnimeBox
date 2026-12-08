import Foundation

enum CatalogRequest: Sendable { case getMost, getAllAnime, getAnimeWithDays }

enum APIError: LocalizedError {
    case badResponse, server(Int), message(String), emptyPlayback
    var errorDescription: String? {
        switch self {
        case .badResponse: "The service returned an invalid response."
        case .server(let code): "The service returned HTTP \(code). Try again shortly."
        case .message(let text): text
        case .emptyPlayback: "No direct video sources were returned. Check your AIOStreams/TorBox configuration or choose another episode."
        }
    }
}

/// UI models retain the original shape so the native interface can be transferred intact.
actor CatalogAPI {
    static let live = CatalogAPI()
    let session: URLSession
    private let manifest: URL?
    private let episodeGuide: EpisodeGuide
    private let subtitleAddons: SubtitleAddons
    private let introDB: IntroDBClient
    private var malIDs: [String: Int] = [:]
    private var details: [String: (Date, AnimeDetail)] = [:]
    private var mappings: [String: EpisodeMetadata] = [:]
    init(session: URLSession = URLSession(configuration: .ephemeral), manifest: URL? = nil) { self.session = session; self.manifest = manifest; self.episodeGuide = EpisodeGuide(session: session); self.subtitleAddons = SubtitleAddons(session: session); self.introDB = IntroDBClient(session: session) }

    func catalog(_ command: CatalogRequest, fields: [String: String] = [:], forceRefresh: Bool = false) async throws -> [Anime] {
        if command == .getAnimeWithDays { return try await airing() }
        return try await discover(page: 1, search: nil, sort: command == .getMost ? "TRENDING_DESC" : "POPULARITY_DESC").items
    }

    func discover(page: Int, search: String? = nil, sort: String = "POPULARITY_DESC") async throws -> CatalogPage {
        struct Shape: Decodable { var Page: PageData }
        struct PageData: Decodable { var media: [CatalogMedia]; var pageInfo: PageInfo }
        struct PageInfo: Decodable { var hasNextPage: Bool }
        let query = """
        query ($page: Int!, $search: String, $sort: [MediaSort]) {
          Page(page: $page, perPage: 40) {
            pageInfo { hasNextPage }
            media(type: ANIME, isAdult: false, search: $search, sort: $sort) { \(CatalogMedia.fields) }
          }
        }
        """
        var vars: [String: Any] = ["page": page, "sort": [search?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? "SEARCH_MATCH" : sort]]
        if let search, !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { vars["search"] = search.trimmingCharacters(in: .whitespacesAndNewlines) }
        let result: Shape = try await graph(query, vars)
        return CatalogPage(items: result.Page.media.map(\.anime), hasNext: result.Page.pageInfo.hasNextPage)
    }

    func airing() async throws -> [Anime] {
        struct Shape: Decodable { var Page: PageData }
        struct PageData: Decodable { var airingSchedules: [Airing] }
        struct Airing: Decodable { var airingAt: Int; var episode: Int; var media: CatalogMedia }
        let start = Int(Calendar.current.startOfDay(for: Date()).timeIntervalSince1970)
        let result: Shape = try await graph("""
        query ($start: Int!, $end: Int!) {
          Page(page: 1, perPage: 50) {
            airingSchedules(airingAt_greater: $start, airingAt_lesser: $end, sort: TIME) {
              airingAt episode media { \(CatalogMedia.fields) }
            }
          }
        }
        """, ["start": start, "end": start + 7 * 86400])
        var seen: Set<String> = []
        return result.Page.airingSchedules.compactMap { row in
            var anime = row.media.anime
            guard seen.insert(anime.id).inserted else { return nil }
            anime.day = String(Calendar.current.component(.weekday, from: Date(timeIntervalSince1970: Double(row.airingAt))))
            anime.latestEpisodeName = "Episode \(row.episode)"
            return anime
        }
    }

    func newlyAddedEpisodes(forceRefresh: Bool = false) async throws -> [Anime] {
        // Recent AniList releases rather than an upload feed from the retired backend.
        struct Shape: Decodable { var Page: PageData }
        struct PageData: Decodable { var airingSchedules: [Airing] }
        struct Airing: Decodable { var episode: Int; var media: CatalogMedia }
        let now = Int(Date().timeIntervalSince1970)
        let result: Shape = try await graph("""
        query ($start: Int!, $end: Int!) { Page(page: 1, perPage: 50) {
          airingSchedules(airingAt_greater: $start, airingAt_lesser: $end, sort: TIME_DESC) {
            episode media { \(CatalogMedia.fields) }
          }
        } }
        """, ["start": now - 7 * 86400, "end": now])
        var seen: Set<String> = []
        return result.Page.airingSchedules.compactMap { row in
            var anime = row.media.anime
            guard seen.insert(anime.id).inserted else { return nil }
            anime.latestEpisodeName = "Episode \(row.episode)"
            return anime
        }
    }

    func shelfUpdates(ids: [Int]) async throws -> [CatalogMedia] {
        struct Shape: Decodable { struct PageData: Decodable { var media: [CatalogMedia] }; var Page: PageData }
        var result: [CatalogMedia] = []
        for start in stride(from: 0, to: ids.count, by: 50) {
            let group = Array(ids[start..<min(start + 50, ids.count)])
            let value: Shape = try await graph("query ($ids: [Int]) { Page(page: 1, perPage: 50) { media(id_in: $ids, type: ANIME) { \(CatalogMedia.fields) } } }", ["ids": group])
            result += value.Page.media
        }
        return result
    }

    func animeDetail(id: String, forceRefresh: Bool = false, includeEpisodeGuide: Bool = true) async throws -> AnimeDetail {
        if !forceRefresh, let (date, detail) = details[id], Date().timeIntervalSince(date) < 300 {
            return includeEpisodeGuide ? await withEpisodeGuide(detail, id: id, refresh: false) : detail
        }
        guard let number = Int(id), number > 0 else { throw APIError.badResponse }
        struct Shape: Decodable { var Media: CatalogMedia }
        let result: Shape = try await graph("""
        query ($id: Int!) { Media(id: $id, type: ANIME) {
          \(CatalogMedia.fields)
          description(asHtml: false) genres duration format averageScore seasonYear
          studios(isMain: true) { nodes { name } }
          relations { nodes { \(CatalogMedia.fields) } }
        } }
        """, ["id": number])
        let media = result.Media
        malIDs[id] = media.idMal
        // Metadata failure does not prevent discovery or access to known aired episodes.
        let metadata = try? await episodeMetadata(id: id, refresh: forceRefresh)
        let episodes = Self.episodes(media: media, metadata: metadata)
        let detail = AnimeDetail(summary: AnimeSummary(age: media.format, rank: media.averageScore.map { String($0) + "%" }, relatedID: id),
            more: AnimeMoreDetails(story: media.description?.replacingOccurrences(of: "<br>", with: "\n").replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression), genres: media.genres?.joined(separator: " · ")),
            episodes: episodes, settings: nil, information: SeriesInformation(format: media.format, duration: media.duration,
                studios: media.studios?.nodes.map(\.name) ?? [], nextEpisode: media.nextAiringEpisode?.episode,
                nextAiringAt: media.nextAiringEpisode?.airingAt, source: "AniList · episode metadata: ani.zip"))
        details[id] = (Date(), detail)
        return includeEpisodeGuide ? await withEpisodeGuide(detail, id: id, refresh: forceRefresh) : detail
    }

    func refreshEpisodeGuide(id: String, forceRefresh: Bool = false) async -> AnimeDetail? {
        guard let detail = details[id]?.1 else { return nil }
        return await withEpisodeGuide(detail, id: id, refresh: forceRefresh, waitForRefresh: true)
    }

    private func withEpisodeGuide(_ detail: AnimeDetail, id: String, refresh: Bool, waitForRefresh: Bool = false) async -> AnimeDetail {
        guard let malID = malIDs[id] ?? mappings[id]?.mappings?.mal_id else { return detail }
        let flags: [Int: EpisodeClassification]
        if waitForRefresh {
            flags = (try? await episodeGuide.classifications(malID: malID, refresh: refresh)) ?? [:]
        } else {
            flags = await episodeGuide.cachedClassifications(malID: malID)
            // Guide outages must not delay opening a series, starting playback or loading a plan.
            Task {
                if let updated = try? await episodeGuide.classifications(malID: malID, refresh: refresh), let current = details[id]?.1 {
                    var value = current; value.episodes = value.episodes.applying(updated); details[id] = (Date(), value)
                }
            }
        }
        var enriched = detail
        enriched.episodes = detail.episodes.applying(flags)
        details[id] = (Date(), enriched)
        return enriched
    }

    static func episodes(media: CatalogMedia, metadata: EpisodeMetadata?, now: Date = Date()) -> [Episode] {
        let count: Int
        if let next = media.nextAiringEpisode { count = max(0, next.episode - 1) }
        else if media.status == "FINISHED" { count = media.episodes ?? 0 }
        else { count = metadata?.releasedEpisodeCount(now: now) ?? 0 }
        guard count > 0 else { return [] }
        return (1...count).reversed().map { number in
            let info = metadata?.episodes?[String(number)]
            let title = info?.title?["en"] ?? nil
            return Episode(id: EpisodeKey(mediaID: media.id, number: number).description,
                name: "Episode \(number)" + (title.map { " · " + $0 } ?? ""),
                image170: info?.image, image300: info?.image, filer: nil, enableComment: "0")
        }
    }

    func relatedAnime(animeID: String, relatedID: String?) async throws -> [Anime] {
        struct Shape: Decodable { var Media: Media }
        struct Media: Decodable { var relations: Relations }
        struct Relations: Decodable { var nodes: [CatalogMedia] }
        guard let id = Int(animeID) else { throw APIError.badResponse }
        let result: Shape = try await graph("query ($id: Int!) { Media(id: $id, type: ANIME) { relations { nodes { \(CatalogMedia.fields) } } } }", ["id": id])
        return result.Media.relations.nodes.filter { $0.type == nil || $0.type == "ANIME" }.map(\.anime)
    }

    func episodeMetadata(id: String, refresh: Bool = false) async throws -> EpisodeMetadata {
        if !refresh, let cached = mappings[id] { return cached }
        var components = URLComponents(string: "https://api.ani.zip/mappings")!
        components.queryItems = [URLQueryItem(name: "anilist_id", value: id)]
        var request = URLRequest(url: components.url!, timeoutInterval: 15)
        request.setValue("Mozilla/5.0 AnimeBox/1.0", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        try Self.validate(response)
        let value = try JSONDecoder().decode(EpisodeMetadata.self, from: data)
        guard value.mappings?.anilist_id == Int(id) else { throw APIError.message("Episode provider returned a different AniList series.") }
        mappings[id] = value
        return value
    }

    func playbackSegments(epID: String, isMovie: Bool, endpoint: String) async throws -> IntroDBSegments {
        guard let key = EpisodeKey(epID) else { throw APIError.badResponse }
        let mapping = try await episodeMetadata(id: String(key.mediaID))
        let identity: IntroDBIdentity
        if isMovie || mapping.mappings?.type?.lowercased() == "movie" {
            guard key.number == 1 else { throw APIError.badResponse }
            var imdbID: String?
            if let kitsuID = mapping.mappings?.kitsu_id {
                imdbID = (try? await subtitleAddons.kitsuMetadata(id: kitsuID, movie: true))?.imdb_id
            }
            if imdbID == nil, let imdb = mapping.mappings?.imdb_id,
               imdb.range(of: #"^tt[0-9]+$"#, options: .regularExpression) != nil {
                imdbID = imdb
            }
            guard let imdbID else { throw APIError.badResponse }
            identity = .init(imdbID: imdbID)
        } else {
            guard let kitsuID = mapping.mappings?.kitsu_id else { throw APIError.badResponse }
            let metadata = try await subtitleAddons.kitsuMetadata(id: kitsuID)
            let mapped = try SubtitleAddons.imdbVideoID(key: key, kitsuID: kitsuID, metadata: metadata).split(separator: ":")
            guard mapped.count == 3, let season = Int(mapped[1]), let episode = Int(mapped[2]) else { throw APIError.badResponse }
            identity = .init(imdbID: String(mapped[0]), season: season, episode: episode)
        }
        try Task.checkCancellation()
        return try await introDB.segments(for: identity, endpoint: endpoint)
    }

    func playbackSources(epID: String) async throws -> [StreamCandidate] {
        guard manifest != nil || AddonConfiguration.playbackEnabled else { throw APIError.message("AIOStreams is disabled. Enable it in Settings → Add-ons to find playback sources.") }
        guard let key = EpisodeKey(epID) else { throw APIError.message("This episode has no verified source identity.") }
        let metadata: EpisodeMetadata
        do { metadata = try await episodeMetadata(id: String(key.mediaID)) }
        catch {
            let media = try await AniListClient(session: session).media(id: key.mediaID)
            guard let mal = media.idMal else { throw APIError.message("No verified source mapping is available for this series.") }
            metadata = EpisodeMetadata(mappings: .init(anilist_id: key.mediaID, kitsu_id: nil, mal_id: mal, type: nil))
        }
        guard let identity = metadata.streamID(episode: key.number) else { throw APIError.message("No verified Kitsu or MAL mapping is available for this series.") }
        let client = AIOStreamsClient(session: session)
        let episode = metadata.episodes?[String(key.number)]
        func compatibleIdentity(_ streams: [StreamCandidate]) -> [StreamCandidate] {
            streams.filter {
                SubtitleAddons.matchesEpisode($0.filename, absolute: key.number,
                    season: episode?.seasonNumber, episode: episode?.episodeNumber, allowOtherSeasons: true)
            }
        }
        do {
            let streams = compatibleIdentity(try await client.streams(videoID: identity, manifest: manifest))
            if !streams.isEmpty { return streams }
        } catch {
            try Task.checkCancellation()
            guard identity.hasPrefix("kitsu:"), metadata.mappings?.mal_id != nil else { throw error }
        }
        if identity.hasPrefix("kitsu:"), let mal = metadata.mappings?.mal_id {
            let streams = compatibleIdentity(try await client.streams(videoID: "mal:\(mal):\(key.number)", manifest: manifest))
            if !streams.isEmpty { return streams }
        }
        throw APIError.emptyPlayback
    }

    func subtitleSources(epID: String, source: StreamCandidate?, manifest: URL? = nil, language: String = PlaybackPreferences.subtitleLanguage()) async throws -> [StreamSubtitle] {
        if manifest == nil { return try await subtitleSearch(epID: epID, source: source, language: language) }
        guard let key = EpisodeKey(epID) else { throw APIError.badResponse }
        let mapping = try await episodeMetadata(id: String(key.mediaID))
        return try await subtitleAddons.subtitles(key: key, mapping: mapping, source: source,
            manifest: manifest ?? SubtitleAddonCredentials.manifest, language: language)
    }

    func subtitleSearch(epID: String, source: StreamCandidate?, language: String, providers: [SubtitleProvider] = AddonConfiguration.enabledSubtitleProviders,
                        onProvider: (@Sendable (SubtitleProviderResult) -> Void)? = nil) async throws -> [StreamSubtitle] {
        guard !providers.isEmpty else { return [] }
        guard let key = EpisodeKey(epID) else { throw APIError.badResponse }
        let mapping = try await episodeMetadata(id: String(key.mediaID))
        let prepared = try await subtitleAddons.preparedSource(source)
        let client = subtitleAddons
        let results = await withTaskGroup(of: SubtitleProviderResult.self, returning: [StreamSubtitle].self) { group in
            for provider in providers {
                group.addTask {
                    do {
                        let rows = try await client.subtitles(key: key, mapping: mapping, source: prepared, manifest: provider.manifest, language: language, sourcePrepared: true)
                        let tracks = rows.map { row -> StreamSubtitle in
                            var row = row; row.providerID = provider.id; row.providerName = provider.name; return row
                        }
                        return .init(id: provider.id, name: provider.name, tracks: tracks, failed: false)
                    } catch { return .init(id: provider.id, name: provider.name, tracks: [], failed: true) }
                }
            }
            var completed: [SubtitleProviderResult] = []
            for await result in group {
                guard !Task.isCancelled else { group.cancelAll(); break }
                completed.append(result); onProvider?(result)
            }
            let order = Dictionary(uniqueKeysWithValues: providers.enumerated().map { ($0.element.id, $0.offset) })
            var seen = Set<URL>()
            return completed.sorted { (order[$0.id] ?? 0) < (order[$1.id] ?? 0) }.flatMap(\.tracks)
                .filter { seen.insert($0.url).inserted }.enumerated().sorted {
                    let a = $0.element.match?.rank ?? 2, b = $1.element.match?.rank ?? 2
                    return a == b ? $0.offset < $1.offset : a < b
                }.map(\.element)
        }
        try Task.checkCancellation()
        return results
    }

    func playback(epID: String, quality: String) async throws -> PlaybackSource {
        let sources = try await playbackSources(epID: epID)
        guard let source = sources.first(where: { $0.headers.isEmpty }) else { throw APIError.emptyPlayback }
        return PlaybackSource(url: source.url, note: source.title)
    }

    private func graph<T: Decodable>(_ query: String, _ variables: [String: Any]) async throws -> T {
        var request = URLRequest(url: URL(string: "https://graphql.anilist.co")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["query": query, "variables": variables])
        request.timeoutInterval = 20
        let (data, response) = try await ReadRequest.data(for: request, session: session)
        try Self.validate(response)
        let envelope = try JSONDecoder().decode(CatalogEnvelope<T>.self, from: data)
        if let message = envelope.errors?.first?.message { throw APIError.message(message) }
        guard let result = envelope.data else { throw APIError.badResponse }
        return result
    }

    static func validate(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { throw APIError.badResponse }
        guard (200..<300).contains(http.statusCode) else { throw APIError.server(http.statusCode) }
    }
}

struct CatalogPage { var items: [Anime]; var hasNext: Bool }
private struct CatalogEnvelope<T: Decodable>: Decodable {
    struct Failure: Decodable { var message: String }
    var data: T?; var errors: [Failure]?
}

struct CatalogMedia: Decodable {
    struct Title: Decodable { var romaji: String?; var english: String?; var native: String? }
    struct Cover: Decodable { var large: String?; var extraLarge: String? }
    struct DateValue: Decodable { var year: Int? }
    struct Airing: Decodable { var episode: Int; var airingAt: Int }
    struct Studios: Decodable { struct Studio: Decodable { var name: String }; var nodes: [Studio] }
    var id: Int; var idMal: Int?; var title: Title; var coverImage: Cover?
    var status: String?; var startDate: DateValue?; var episodes: Int?; var nextAiringEpisode: Airing?
    var description: String?; var genres: [String]?; var duration: Int?; var format: String?
    var averageScore: Int?; var seasonYear: Int?; var studios: Studios?; var type: String?
    var popularity: Int?
    static let fields = "id idMal type title { romaji english native } coverImage { large extraLarge } status startDate { year } episodes format genres popularity nextAiringEpisode { episode airingAt }"
    var anime: Anime {
        var value = Anime(id: String(id), name: title.english ?? title.romaji ?? title.native ?? "Anime #\(id)",
            image: coverImage?.extraLarge ?? coverImage?.large,
            status: status == "FINISHED" ? "Completed" : (status == "RELEASING" ? "Ongoing" : status?.capitalized),
            year: startDate?.year.map(String.init), keywords: [title.romaji, title.native].compactMap { $0 }.joined(separator: " "))
        value.titleEnglish = title.english; value.titleRomaji = title.romaji; value.titleNative = title.native
        value.format = format; value.genres = genres; value.totalEpisodes = episodes; value.popularity = popularity; value.airingStatus = status
        return value
    }
}
