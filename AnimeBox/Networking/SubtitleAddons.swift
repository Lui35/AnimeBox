import Foundation
import Security

actor SubtitleAddons {
    static let defaultManifest = URL(string: "https://opensubtitles-v3.strem.io/manifest.json")!
    private struct Manifest: Decodable {
        struct Resource: Decodable {
            var name: String
            var idPrefixes: [String]? = nil
            init(from decoder: Decoder) throws {
                let value = try decoder.singleValueContainer()
                if let string = try? value.decode(String.self) { name = string }
                else {
                    struct Object: Decodable { var name: String; var idPrefixes: [String]? }
                    let object = try value.decode(Object.self); name = object.name; idPrefixes = object.idPrefixes
                }
            }
        }
        var resources: [Resource]; var idPrefixes: [String]?; var types: [String]?
        var prefixes: [String]? { idPrefixes ?? resources.first(where: { $0.name == "subtitles" })?.idPrefixes }
    }
    struct KitsuMeta: Decodable {
        struct Video: Decodable { var id: String; var imdbSeason: Int?; var imdbEpisode: Int? }
        var id: String; var imdb_id: String?; var videos: [Video]?
    }
    private let session: URLSession
    private var kitsu: [Int: KitsuMeta] = [:]
    private var manifests: [URL: (Date, Manifest)] = [:]
    init(session: URLSession) { self.session = session }

    static func manifestURL(_ value: String) throws -> URL {
        guard let url = try? AIOStreamsClient.manifestURL(value) else {
            throw APIError.message("Paste an HTTPS subtitle addon link ending in manifest.json.")
        }
        return url
    }
    func validate(_ url: URL) async throws { _ = try await manifest(url) }

    func subtitles(key: EpisodeKey, mapping: EpisodeMetadata, source: StreamCandidate?, manifest url: URL, language: String) async throws -> [StreamSubtitle] {
        guard mapping.mappings?.anilist_id == key.mediaID, let kitsuID = mapping.mappings?.kitsu_id else {
            throw APIError.message("No verified subtitle episode mapping is available for this series.")
        }
        let manifest = try await manifest(url)
        let kitsuVideoID = "kitsu:\(kitsuID):\(key.number)"
        let videoID: String
        if manifest.prefixes?.contains(where: { kitsuVideoID.hasPrefix($0) }) == true {
            videoID = kitsuVideoID
        } else {
            let metadata: KitsuMeta
            if let saved = kitsu[kitsuID] { metadata = saved }
            else {
                struct Shape: Decodable { var meta: KitsuMeta }
                let endpoint = URL(string: "https://anime-kitsu.strem.fun/meta/series/kitsu:\(kitsuID).json")!
                let value: Shape = try await read(endpoint)
                guard value.meta.id == "kitsu:\(kitsuID)" else { throw APIError.badResponse }
                metadata = value.meta; kitsu[kitsuID] = metadata
            }
            videoID = try Self.imdbVideoID(key: key, kitsuID: kitsuID, metadata: metadata)
            if let prefixes = manifest.prefixes, !prefixes.isEmpty, !prefixes.contains(where: { videoID.hasPrefix($0) }) {
                throw APIError.message("This subtitle addon does not support the episode’s identifier.")
            }
        }
        let endpoint = Self.subtitleURL(manifest: url, videoID: videoID, source: source)
        struct Shape: Decodable {
            struct Row: Decodable {
                var id: String?; var url: URL; var lang: String
                var movieReleaseName: String?; var subtitleFileName: String?
            }
            var subtitles: [Row]
        }
        let response: Shape = try await read(endpoint)
        var seen: Set<URL> = []
        return response.subtitles.compactMap { row in
            guard row.url.scheme == "https", row.url.host != nil, row.url.user == nil, row.url.password == nil,
                  TrackLanguage.matches(row.lang, preferred: language), seen.insert(row.url).inserted else { return nil }
            let release = row.movieReleaseName ?? row.subtitleFileName
            return StreamSubtitle(id: "addon:" + (row.id ?? row.url.absoluteString), url: row.url, lang: row.lang,
                name: release.map { String($0.prefix(100)) })
        }
    }

    static func imdbVideoID(key: EpisodeKey, kitsuID: Int, metadata: KitsuMeta) throws -> String {
        guard metadata.id == "kitsu:\(kitsuID)", let imdb = metadata.imdb_id,
              imdb.range(of: #"^tt[0-9]+$"#, options: .regularExpression) != nil,
              let video = metadata.videos?.first(where: { $0.id == "kitsu:\(kitsuID):\(key.number)" }),
              let season = video.imdbSeason, let episode = video.imdbEpisode, season > 0, episode > 0 else {
            // TVDB season numbering is not interchangeable with IMDb (e.g. Black Clover).
            throw APIError.message("No verified IMDb season and episode mapping is available for subtitles.")
        }
        return "\(imdb):\(season):\(episode)"
    }

    static func subtitleURL(manifest: URL, videoID: String, source: StreamCandidate?) -> URL {
        var parts = URLComponents(url: manifest.deletingLastPathComponent(), resolvingAgainstBaseURL: false)!
        parts.fragment = nil
        var extras: [URLQueryItem] = []
        if let hash = source?.videoHash, hash.range(of: #"^[a-fA-F0-9]{16}$"#, options: .regularExpression) != nil { extras.append(.init(name: "videoHash", value: hash)) }
        if let size = source?.videoSize, size > 0 { extras.append(.init(name: "videoSize", value: String(size))) }
        if let filename = source?.filename, !filename.isEmpty { extras.append(.init(name: "filename", value: String(filename.prefix(1024)))) }
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let encoded = extras.map { $0.name + "=" + ($0.value ?? "").addingPercentEncoding(withAllowedCharacters: allowed)! }.joined(separator: "&")
        let suffix = encoded.isEmpty ? "" : "/" + encoded
        parts.percentEncodedPath = parts.percentEncodedPath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            .withLeadingSlash + "/subtitles/series/" + videoID + suffix + ".json"
        return parts.url!
    }
    private func manifest(_ url: URL) async throws -> Manifest {
        if let (date, value) = manifests[url], Date().timeIntervalSince(date) < 3600 { return value }
        let value: Manifest = try await read(url)
        guard value.resources.contains(where: { $0.name == "subtitles" }), value.types?.contains("series") != false else {
            throw APIError.message("This addon does not provide series subtitles.")
        }
        manifests[url] = (Date(), value); return value
    }
    private func read<T: Decodable>(_ url: URL) async throws -> T {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await ReadRequest.data(for: request, session: session)
        try CatalogAPI.validate(response)
        guard data.count <= 5 * 1024 * 1024 else { throw APIError.badResponse }
        return try JSONDecoder().decode(T.self, from: data)
    }
}
private extension String { var withLeadingSlash: String { isEmpty ? "" : "/" + self } }

enum SubtitleAddonCredentials {
    private static let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.alilui.animebox.subtitle-addon", kSecAttrAccount as String: "manifest"]
    static var manifest: URL { load().flatMap { try? SubtitleAddons.manifestURL($0) } ?? SubtitleAddons.defaultManifest }
    static func save(_ value: String) throws {
        _ = try SubtitleAddons.manifestURL(value)
        let data = Data(value.utf8)
        let attributes: [String: Any] = [kSecValueData as String: data, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let result = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if result == errSecItemNotFound {
            guard SecItemAdd(query.merging(attributes) { _, b in b } as CFDictionary, nil) == errSecSuccess else { throw APIError.message("Could not save the subtitle addon in Keychain.") }
        } else if result != errSecSuccess { throw APIError.message("Could not update the subtitle addon.") }
    }
    static func load() -> String? {
        var q = query; q[kSecReturnData as String] = true; q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func reset() { SecItemDelete(query as CFDictionary) }
}
