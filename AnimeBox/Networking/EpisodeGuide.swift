import Foundation

struct EpisodeClassification: Codable, Equatable, Sendable {
    var filler: Bool
    var recap: Bool
}

actor EpisodeGuide {
    private struct Cache: Codable { var expiresAt: Date; var entries: [Int: EpisodeClassification] }
    private let session: URLSession
    private let directory: URL?
    private var cache: [Int: Cache] = [:]
    private var pending: [Int: Task<[Int: EpisodeClassification], Error>] = [:]
    private var nextRequest = Date.distantPast

    init(session: URLSession, directory: URL? = URL.applicationSupportDirectory.appending(path: "AnimeBoxEpisodeGuide")) {
        self.session = session; self.directory = directory
    }

    func cachedClassifications(malID: Int) -> [Int: EpisodeClassification] {
        if cache[malID] == nil, let file = directory?.appending(path: "\(malID).json"), let data = try? Data(contentsOf: file) {
            cache[malID] = try? JSONDecoder().decode(Cache.self, from: data)
        }
        return cache[malID]?.entries ?? FillerFallbacks.entries(malID: malID)
    }

    func classifications(malID: Int, refresh: Bool = false) async throws -> [Int: EpisodeClassification] {
        guard malID > 0 else { return [:] }
        if let task = pending[malID] {
            if !refresh {
                let available = cache[malID]?.entries ?? FillerFallbacks.entries(malID: malID)
                if !available.isEmpty { return available }
            }
            return try await task.value
        }
        if cache[malID] == nil, let file = directory?.appending(path: "\(malID).json"), let data = try? Data(contentsOf: file) {
            cache[malID] = try? JSONDecoder().decode(Cache.self, from: data)
        }
        if !refresh, let value = cache[malID], value.expiresAt > Date() { return value.entries }
        let fallback = FillerFallbacks.entries(malID: malID)
        let task = Task {
            defer { pending[malID] = nil }
            do {
                let entries = try await fetch(malID: malID)
                let value = Cache(expiresAt: Date().addingTimeInterval(24 * 3600), entries: entries)
                cache[malID] = value
                if let directory {
                    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                    if let data = try? JSONEncoder().encode(value) { try? data.write(to: directory.appending(path: "\(malID).json"), options: .atomic) }
                }
                return entries
            } catch {
                if let old = cache[malID], !old.entries.isEmpty { return old.entries }
                if !fallback.isEmpty { return fallback }
                throw error
            }
        }
        pending[malID] = task
        if !refresh, !fallback.isEmpty { return fallback }
        return try await task.value
    }

    private func fetch(malID: Int) async throws -> [Int: EpisodeClassification] {
        struct Page: Decodable {
            struct Pagination: Decodable { var has_next_page: Bool }
            struct Item: Decodable { var mal_id: Int; var filler: Bool?; var recap: Bool? }
            var data: [Item]; var pagination: Pagination
        }
        var result: [Int: EpisodeClassification] = [:]
        for page in 1...100 {
            // Reserve a slot before suspending so concurrent series respect Jikan's rate limit.
            let slot = max(Date(), nextRequest)
            nextRequest = slot.addingTimeInterval(0.4)
            if slot > Date() { try await Task.sleep(for: .seconds(slot.timeIntervalSinceNow)) }
            var request = URLRequest(url: URL(string: "https://api.jikan.moe/v4/anime/\(malID)/episodes?page=\(page)")!, timeoutInterval: 12)
            request.setValue("AnimeBox/0.2.1", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await ReadRequest.data(for: request, session: session)
            try CatalogAPI.validate(response)
            let value = try JSONDecoder().decode(Page.self, from: data)
            for item in value.data where item.mal_id > 0 {
                guard let filler = item.filler else { continue }
                result[item.mal_id] = .init(filler: filler, recap: item.recap ?? false)
            }
            if !value.pagination.has_next_page { return result }
        }
        throw APIError.badResponse
    }
}

extension Array where Element == Episode {
    func applying(_ classifications: [Int: EpisodeClassification]) -> [Episode] {
        map { episode in
            guard let number = episode.episodeNumber, let classification = classifications[number] else { return episode }
            var result = episode
            result.filer = classification.filler ? "1" : "0"
            return result
        }
    }
}

enum FillerFallbacks {
    private struct Entry: Decodable { var source: String; var checkedAt: String; var episodes: [String: Bool] }
    static func entries(malID: Int) -> [Int: EpisodeClassification] {
        guard let url = Bundle.main.url(forResource: "FillerFallbacks", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let guides = try? JSONDecoder().decode([String: Entry].self, from: data),
              let entry = guides[String(malID)] else { return [:] }
        return Dictionary(uniqueKeysWithValues: entry.episodes.compactMap { key, filler in Int(key).map { ($0, .init(filler: filler, recap: false)) } })
    }
}
