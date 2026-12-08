import Foundation
import Security
import CryptoKit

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
        struct Behavior: Decodable { var configurationRequired: Bool? }
        var resources: [Resource]; var idPrefixes: [String]?; var types: [String]?
        var behaviorHints: Behavior?
        var prefixes: [String]? { idPrefixes ?? resources.first(where: { $0.name == "subtitles" })?.idPrefixes }
    }
    struct KitsuMeta: Decodable {
        struct Video: Decodable { var id: String; var imdbSeason: Int?; var imdbEpisode: Int? }
        var id: String; var imdb_id: String?; var videos: [Video]?
    }
    private let session: URLSession
    private var kitsu: [Int: KitsuMeta] = [:]
    private var manifests: [URL: (Date, Manifest)] = [:]
    private var fingerprints: [String: SubtitleFileIdentity.Fingerprint] = [:]
    init(session: URLSession) { self.session = session }

    static func manifestURL(_ value: String) throws -> URL {
        guard let url = try? AIOStreamsClient.manifestURL(value) else {
            throw APIError.message("Paste an HTTPS subtitle addon link ending in manifest.json.")
        }
        return url
    }
    func validate(_ url: URL) async throws { _ = try await manifest(url) }

    func subtitles(key: EpisodeKey, mapping: EpisodeMetadata, source inputSource: StreamCandidate?, manifest url: URL, language: String, sourcePrepared: Bool = false) async throws -> [StreamSubtitle] {
        guard mapping.mappings?.anilist_id == key.mediaID, let kitsuID = mapping.mappings?.kitsu_id else {
            throw APIError.message("No verified subtitle episode mapping is available for this series.")
        }
        let manifest = try await manifest(url)
        let kitsuVideoID = "kitsu:\(kitsuID):\(key.number)"
        let videoID: String
        let supportsKitsu = manifest.prefixes?.contains(where: { kitsuVideoID.hasPrefix($0) }) == true
        let supportsIMDb = manifest.prefixes == nil || manifest.prefixes!.isEmpty || manifest.prefixes!.contains(where: { $0.hasPrefix("tt") })
        // Prefer verified IMDb numbering when both identifiers are supported.
        // Anime-only titles without an IMDb mapping can still use their verified Kitsu ID.
        if supportsIMDb {
            do {
                let metadata = try await kitsuMetadata(id: kitsuID)
                let imdbID = try Self.imdbVideoID(key: key, kitsuID: kitsuID, metadata: metadata)
                if let prefixes = manifest.prefixes, !prefixes.isEmpty, !prefixes.contains(where: { imdbID.hasPrefix($0) }) {
                    throw APIError.message("This subtitle addon does not support the episode’s identifier.")
                }
                videoID = imdbID
            } catch {
                try Task.checkCancellation()
                guard supportsKitsu else { throw error }
                videoID = kitsuVideoID
            }
        } else if supportsKitsu { videoID = kitsuVideoID }
        else { throw APIError.message("This subtitle addon does not support the episode’s identifier.") }
        let imdbParts = videoID.hasPrefix("tt") ? videoID.split(separator: ":").compactMap { Int($0) } : []
        let source: StreamCandidate?
        if sourcePrepared { source = inputSource } else { source = try await preparedSource(inputSource) }
        let endpoint = Self.subtitleURL(manifest: url, videoID: videoID, source: source)
        struct Shape: Decodable {
            struct Row: Decodable {
                var id: String?; var url: URL; var lang: String
                var movieReleaseName: String?; var subtitleFileName: String?
                var label: String?; var name: String?; var moviehash: String?
                var moviehashmatch: Bool?
                enum CodingKeys: String, CodingKey { case id, url, lang, lang_code, movieReleaseName, releaseName, subtitleFileName, fileName, title, label, name, moviehash, moviehashmatch }
                init(from decoder: Decoder) throws {
                    let c = try decoder.container(keyedBy: CodingKeys.self)
                    id = (try? c.decode(String.self, forKey: .id)) ?? (try? c.decode(Int.self, forKey: .id)).map(String.init)
                    url = try c.decode(URL.self, forKey: .url)
                    lang = try c.decodeIfPresent(String.self, forKey: .lang) ?? c.decode(String.self, forKey: .lang_code)
                    movieReleaseName = try c.decodeIfPresent(String.self, forKey: .movieReleaseName) ?? c.decodeIfPresent(String.self, forKey: .releaseName) ?? c.decodeIfPresent(String.self, forKey: .title)
                    subtitleFileName = try c.decodeIfPresent(String.self, forKey: .subtitleFileName) ?? c.decodeIfPresent(String.self, forKey: .fileName)
                    label = try c.decodeIfPresent(String.self, forKey: .label); name = try c.decodeIfPresent(String.self, forKey: .name)
                    moviehash = try? c.decode(String.self, forKey: .moviehash)
                    moviehashmatch = (try? c.decode(Bool.self, forKey: .moviehashmatch))
                        ?? (try? c.decode(String.self, forKey: .moviehashmatch)).map { ["1", "true"].contains($0.lowercased()) }
                }
            }
            var subtitles: [Row]
        }
        let response: Shape = try await read(endpoint)
        let providerKey = SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
        let validHash = source?.videoHash.flatMap { $0.range(of: #"^[a-fA-F0-9]{16}$"#, options: .regularExpression) != nil ? $0 : nil }
        var seen: Set<URL> = []
        return response.subtitles.compactMap { row in
            guard row.url.scheme == "https", row.url.host != nil, row.url.user == nil, row.url.password == nil,
                  (language == "all" || TrackLanguage.matches(row.lang, preferred: language)), seen.insert(row.url).inserted else { return nil }
            let release = [row.movieReleaseName, row.subtitleFileName, row.label, row.name].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty }
            guard [row.movieReleaseName, row.subtitleFileName].allSatisfy({ Self.matchesEpisode($0, absolute: key.number,
                season: imdbParts.first, episode: imdbParts.count == 2 ? imdbParts[1] : nil) }) else { return nil }
            let hashMatch = validHash != nil && (row.moviehashmatch == true || row.moviehash?.lowercased() == validHash?.lowercased())
            let match: SubtitleMatch = hashMatch ? .hash : (SubtitleMatch.releaseName(release, matches: source?.filename) ? .filename : .unverified)
            let identity = row.id ?? SHA256.hash(data: Data(row.url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
            return StreamSubtitle(id: "addon:" + providerKey + ":" + identity, url: row.url, lang: row.lang,
                name: release.map { String($0.prefix(200)) }, match: match)
        }.enumerated().sorted { a, b in
            let ar = a.element.match?.rank ?? 2, br = b.element.match?.rank ?? 2
            return ar == br ? a.offset < b.offset : ar < br
        }.map(\.element)
    }

    /// Reject explicit episode conflicts; unknown names remain available as unverified results.
    static func matchesEpisode(_ name: String?, absolute: Int, season: Int?, episode: Int?, allowOtherSeasons: Bool = false) -> Bool {
        guard let name else { return true }
        let patterns = [
            #"(?i)(?<![A-Za-z0-9])S(\d{1,2})[ ._-]*E(\d{1,4})(?!\d)"#,
            #"(?i)\bSeason[ ._-]*(\d{1,2})[ ._-]*Episode[ ._-]*(\d{1,4})(?!\d)"#
        ]
        for pattern in patterns {
            if let expression = try? NSRegularExpression(pattern: pattern),
               let match = expression.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)),
               let sr = Range(match.range(at: 1), in: name), let er = Range(match.range(at: 2), in: name),
               let s = Int(name[sr]), let e = Int(name[er]) {
                // Without season mapping, do not confuse season-relative and absolute episode numbers.
                guard let season, let episode else { return true }
                if allowOtherSeasons { return s != season || e == episode || e == absolute }
                return s == season && e == episode
            }
        }
        for pattern in [#"(?i)(?<![A-Za-z0-9])(?:Episode|Ep|E)[ ._-]*(\d{1,4})(?!\d)"#, #"\s-\s*(\d{1,4})(?!\d)(?=\s|_|\[|\(|\.|$)"#] {
            if let expression = try? NSRegularExpression(pattern: pattern),
               let match = expression.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)),
               let range = Range(match.range(at: 1), in: name), let number = Int(name[range]) {
                return number == absolute || number == episode
            }
        }
        return true
    }

    func preparedSource(_ input: StreamCandidate?) async throws -> StreamCandidate? {
        var source = input
        if let original = source, original.videoHash?.range(of: #"^[a-fA-F0-9]{16}$"#, options: .regularExpression) == nil {
            do {
                let fingerprint: SubtitleFileIdentity.Fingerprint
                if let saved = fingerprints[original.cacheKey] { fingerprint = saved }
                else {
                    fingerprint = try await SubtitleFileIdentity.compute(url: original.url, headers: original.headers, session: session)
                    if fingerprints.count >= 32 { fingerprints.removeAll() }
                    fingerprints[original.cacheKey] = fingerprint
                }
                source?.videoHash = fingerprint.hash; source?.videoSize = fingerprint.size
            } catch {
                try Task.checkCancellation() // A server without byte ranges must not prevent subtitle lookup.
            }
        }
        if source?.filename == nil, let candidate = source, ["mkv", "mp4", "m4v", "webm"].contains(candidate.url.pathExtension.lowercased()) {
            source?.filename = candidate.url.lastPathComponent
        }
        return source
    }

    func kitsuMetadata(id: Int, movie: Bool = false) async throws -> KitsuMeta {
        if !movie, let cached = kitsu[id] { return cached }
        struct Shape: Decodable { var meta: KitsuMeta }
        let type = movie ? "movie" : "series"
        let endpoint = URL(string: "https://anime-kitsu.strem.fun/meta/\(type)/kitsu:\(id).json")!
        let result: Shape = try await read(endpoint)
        guard result.meta.id == "kitsu:\(id)" else { throw APIError.badResponse }
        if !movie { kitsu[id] = result.meta }
        return result.meta
    }

    static func imdbVideoID(key: EpisodeKey, kitsuID: Int, metadata: KitsuMeta) throws -> String {
        guard metadata.id == "kitsu:\(kitsuID)", let imdb = metadata.imdb_id,
              imdb.range(of: #"^tt[0-9]+$"#, options: .regularExpression) != nil,
              let matches = metadata.videos?.filter({ $0.id == "kitsu:\(kitsuID):\(key.number)" }),
              matches.count == 1, let video = matches.first,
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
        guard value.resources.contains(where: { $0.name == "subtitles" }), value.types?.contains("series") != false,
              value.behaviorHints?.configurationRequired != true else {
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
