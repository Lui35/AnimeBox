import Foundation
import UIKit

struct AddonManifest: Decodable, Sendable {
    struct Resource: Decodable, Sendable {
        let name: String
        var types: [String]? = nil
        var idPrefixes: [String]? = nil

        init(from decoder: Decoder) throws {
            if let name = try? decoder.singleValueContainer().decode(String.self) {
                self.name = name
            } else {
                let fields = try decoder.container(keyedBy: CodingKeys.self)
                name = try fields.decode(String.self, forKey: .name)
                types = try fields.decodeIfPresent([String].self, forKey: .types)
                idPrefixes = try fields.decodeIfPresent([String].self, forKey: .idPrefixes)
            }
        }

        private enum CodingKeys: String, CodingKey { case name, types, idPrefixes }
    }

    struct Behavior: Decodable, Sendable { var configurationRequired: Bool? }
    var name: String?
    var resources: [Resource]
    var types: [String]?
    var idPrefixes: [String]?
    var logo: String?
    var icon: String?
    var behaviorHints: Behavior?

    func logoURL(relativeTo url: URL) -> URL? {
        [logo, icon].lazy.compactMap { Self.artworkURL($0, relativeTo: url) }.first
    }

    static func artworkURL(_ value: String?, relativeTo base: URL) -> URL? {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let url = URL(string: value, relativeTo: base)?.absoluteURL,
              url.scheme == "https", url.host != nil, url.user == nil, url.password == nil else { return nil }
        return url
    }

    var supportsAnimeMetadata: Bool {
        behaviorHints?.configurationRequired != true &&
            (!metadataTypes(movie: false, identifier: "anilist:1").isEmpty ||
             !metadataTypes(movie: true, identifier: "anilist:1").isEmpty)
    }

    func metadataTypes(movie: Bool, identifier: String) -> [String] {
        let candidates = movie ? ["movie", "anime.movie", "anime"] : ["series", "anime.series", "anime"]
        return candidates.filter { type in
            resources.contains { resource in
                guard resource.name == "meta" else { return false }
                if let types = resource.types ?? types, !types.isEmpty, !types.contains(type) { return false }
                let prefixes = resource.idPrefixes ?? idPrefixes ?? []
                return prefixes.isEmpty || prefixes.contains { identifier.hasPrefix($0) }
            }
        }
    }
}

struct AddonSeriesMetadata: Sendable {
    var poster: URL?
    var background: URL?
    var rating: Double?
    var imdbURL: URL?
}

enum AddonLogo {
    case bitmap(UIImage)
    case svg(Data)
}

actor AddonMetadataClient {
    static let shared = AddonMetadataClient()

    private struct Meta: Decodable {
        var id: String
        var aniListID: Int?
        var poster: String?
        var background: String?
        var imdbRating: Double?
        var imdbID: String?

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            id = try fields.decode(String.self, forKey: .id)
            aniListID = (try? fields.decode(Int.self, forKey: .aniListID))
                ?? (try? fields.decode(String.self, forKey: .aniListID)).flatMap(Int.init)
            imdbID = (try? fields.decode(String.self, forKey: .imdbID))
                ?? (try? fields.decode(String.self, forKey: .externalIMDbID))
            poster = try? fields.decode(String.self, forKey: .poster)
            background = try? fields.decode(String.self, forKey: .background)
            imdbRating = (try? fields.decode(Double.self, forKey: .imdbRating))
                ?? (try? fields.decode(String.self, forKey: .imdbRating)).flatMap(Double.init)
        }

        enum CodingKeys: String, CodingKey {
            case id, poster, background, imdbRating
            case aniListID = "_anilistId"
            case imdbID = "imdb_id"
            case externalIMDbID = "_imdbId"
        }
    }

    private struct Envelope: Decodable { var meta: Meta? }
    private let session: URLSession
    private var logos: [URL: (Date, AddonLogo)] = [:]
    private var manifests: [URL: (Date, AddonManifest)] = [:]
    private var manifestTasks: [URL: Task<AddonManifest, Error>] = [:]
    private var metadata: [URL: (Date, AddonSeriesMetadata?)] = [:]
    private var metadataTasks: [URL: Task<AddonSeriesMetadata?, Never>] = [:]

    init(session: URLSession? = nil) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpMaximumConnectionsPerHost = 4
        self.session = session ?? URLSession(configuration: configuration)
    }

    func manifest(_ url: URL, refresh: Bool = false) async throws -> AddonManifest {
        if let task = manifestTasks[url] { return try await task.value }
        if !refresh, let (expires, cached) = manifests[url], expires > Date() { return cached }
        let task = Task { try await read(AddonManifest.self, at: url) }
        manifestTasks[url] = task
        defer { manifestTasks[url] = nil }
        let result = try await task.value
        manifests = manifests.filter { $0.value.0 > Date() }
        manifests[url] = (Date().addingTimeInterval(900), result)
        return result
    }

    func logo(_ manifestURL: URL) async throws -> AddonLogo? {
        guard let url = try await manifest(manifestURL).logoURL(relativeTo: manifestURL) else { return nil }
        if let (expires, logo) = logos[url], expires > Date() { return logo }
        let (data, response) = try await session.data(for: URLRequest(url: url, timeoutInterval: 8))
        try CatalogAPI.validate(response)
        guard !data.isEmpty, data.count <= 8 * 1_024 * 1_024 else { return nil }
        let logo: AddonLogo
        if response.mimeType == "image/svg+xml" || url.pathExtension.lowercased() == "svg" {
            logo = .svg(data)
        } else if let image = ArtworkPipeline.downsample(data: data, maximumPixelSize: 156) {
            logo = .bitmap(image)
        } else {
            return nil
        }
        logos = logos.filter { $0.value.0 > Date() }
        logos[url] = (Date().addingTimeInterval(900), logo)
        return logo
    }

    func series(_ anime: Anime, manifest url: URL) async -> AddonSeriesMetadata? {
        guard let id = Int(anime.id), id > 0 else { return nil }
        let identifier = "anilist:\(id)"
        let movie = anime.format == "MOVIE"
        let key = Self.endpoint(url, type: movie ? "movie" : "series", identifier: identifier)
        if let (expires, value) = metadata[key], expires > Date() { return value }
        if let task = metadataTasks[key] { return await task.value }
        let task = Task { await fetchSeries(id: id, identifier: identifier, movie: movie, manifest: url) }
        metadataTasks[key] = task
        defer { metadataTasks[key] = nil }
        let value = await task.value
        if metadata.count >= 512, let oldest = metadata.min(by: { $0.value.0 < $1.value.0 })?.key {
            metadata[oldest] = nil
        }
        metadata[key] = (Date().addingTimeInterval(value == nil ? 45 : 900), value)
        return value
    }

    private func fetchSeries(id: Int, identifier: String, movie: Bool, manifest url: URL) async -> AddonSeriesMetadata? {
        guard let manifest = try? await manifest(url) else { return nil }
        for type in manifest.metadataTypes(movie: movie, identifier: identifier) {
            let endpoint = Self.endpoint(url, type: type, identifier: identifier)
            guard let row = try? await read(Envelope.self, at: endpoint).meta,
                  !row.id.isEmpty, row.aniListID.map({ $0 == id }) ?? true,
                  !row.id.hasPrefix("anilist:") || row.id == identifier else { continue }
            let poster = AddonManifest.artworkURL(row.poster, relativeTo: endpoint)
            let background = AddonManifest.artworkURL(row.background, relativeTo: endpoint)
            let rating = row.imdbRating.flatMap { (0...10).contains($0) && $0 > 0 ? $0 : nil }
            if poster != nil || background != nil || rating != nil {
                let imdbID = row.imdbID ?? row.id
                let imdbURL = imdbID.range(of: #"^tt[0-9]+$"#, options: .regularExpression) == nil
                    ? nil : URL(string: "https://www.imdb.com/title/" + imdbID + "/")
                return AddonSeriesMetadata(poster: poster, background: background, rating: rating, imdbURL: imdbURL)
            }
        }
        return nil
    }

    private static func endpoint(_ manifest: URL, type: String, identifier: String) -> URL {
        manifest.deletingLastPathComponent().appendingPathComponent("meta")
            .appendingPathComponent(type).appendingPathComponent(identifier + ".json")
    }

    private func read<T: Decodable>(_ type: T.Type, at url: URL) async throws -> T {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("AnimeBox/\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        try CatalogAPI.validate(response)
        return try JSONDecoder().decode(type, from: data)
    }
}
