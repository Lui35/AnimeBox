import Foundation
import Security
import CryptoKit

struct EpisodeKey: Hashable, Sendable, CustomStringConvertible {
    let mediaID: Int
    let number: Int
    init(mediaID: Int, number: Int) { self.mediaID = mediaID; self.number = number }
    init?(_ value: String) {
        let parts = value.split(separator: ":")
        guard parts.count == 3, parts[0] == "anilist", let id = Int(parts[1]), id > 0,
              let episode = Int(parts[2]), episode > 0 else { return nil }
        self.init(mediaID: id, number: episode)
    }
    var description: String { "anilist:\(mediaID):\(number)" }
}

struct EpisodeMetadata: Decodable {
    struct Mapping: Decodable { var anilist_id: Int?; var kitsu_id: Int?; var mal_id: Int?; var type: String?; var imdb_id: String? = nil }
    struct Item: Decodable {
        // ani.zip includes null values for untranslated titles.
        var title: [String: String?]?
        var image: String?
        var airDate: String?
        var seasonNumber: Int?
        var episodeNumber: Int?
    }
    var mappings: Mapping?
    var episodes: [String: Item]?
    func streamID(episode: Int) -> String? {
        guard episode > 0 else { return nil }
        if let id = mappings?.kitsu_id { return "kitsu:\(id):\(episode)" }
        if let id = mappings?.mal_id { return "mal:\(id):\(episode)" }
        return nil
    }
    func releasedEpisodeCount(now: Date) -> Int {
        let formatter = DateFormatter(); formatter.dateFormat = "yyyy-MM-dd"; formatter.locale = Locale(identifier: "en_US_POSIX")
        return episodes?.compactMap { key, item -> Int? in
            guard let number = Int(key), number > 0, let date = item.airDate.flatMap(formatter.date(from:)), date <= now else { return nil }
            return number
        }.max() ?? 0
    }
}

struct StreamSubtitle: Decodable, Hashable, Identifiable, Sendable {
    var id: String
    var url: URL
    var lang: String
    var name: String? = nil
    var match: SubtitleMatch? = nil
    var providerID: String? = nil
    var providerName: String? = nil
}

enum SubtitleMatch: String, Codable, Sendable {
    case hash, filename, unverified
    var rank: Int { switch self { case .hash: 0; case .filename: 1; case .unverified: 2 } }
    var label: String { switch self { case .hash: "Provider hash match"; case .filename: "Release name match"; case .unverified: "Episode match · timing unverified" } }
    static func releaseName(_ name: String?, matches filename: String?) -> Bool {
        func normalized(_ value: String) -> String {
            let ext = (value as NSString).pathExtension.lowercased()
            let base = (["srt", "vtt", "ass", "ssa", "sub", "mkv", "mp4", "m4v", "webm", "avi"].contains(ext)
                ? (value as NSString).deletingPathExtension : value).lowercased()
            return base.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(String.init).joined()
        }
        guard let name, let filename else { return false }
        let a = normalized(name), b = normalized(filename)
        return a.count >= 8 && a == b
    }
}

struct StreamCandidate: Identifiable, Hashable, Sendable {
    var id: String { url.absoluteString }
    var url: URL
    var title: String
    var subtitles: [StreamSubtitle]
    var headers: [String: String]
    var filename: String? = nil
    var videoHash: String? = nil
    var videoSize: Int64? = nil
    var providerName: String? = nil
    var providerDescription: String? = nil

    var providerLabel: String {
        providerName?.split(whereSeparator: \.isNewline).first.map(String.init) ?? "AIOStreams"
    }
    var releaseLabel: String { filename ?? providerDescription ?? (title.isEmpty ? "Direct video" : title) }
    var qualityLabel: String? {
        let value = [providerName, providerDescription, filename, title].compactMap { $0 }.joined(separator: " ")
        return value.range(of: #"(?i)\b(?:2160p|1440p|1080[pi]|720p|576p|480p|360p|4k|8k)\b"#, options: .regularExpression).map { String(value[$0]) }
    }
    var cacheKey: String {
        let value = (url.host ?? "") + url.path + title
        return SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }
    var isMatroska: Bool { ["mkv", "webm"].contains(url.pathExtension.lowercased()) || ["mkv", "webm"].contains((filename as NSString?)?.pathExtension.lowercased() ?? "") }
    var isPCCompatible: Bool { headers.isEmpty && (isMatroska || ["mp4", "m4v"].contains(url.pathExtension.lowercased())) }
    var hasMediaExtension: Bool {
        let extensions = [url.pathExtension, (filename as NSString?)?.pathExtension ?? ""]
        return extensions.contains { ["mp4", "m4v", "m3u8", "mov", "mkv", "webm", "avi", "ts"].contains($0.lowercased()) }
    }
}

struct AIOStreamsClient {
    let session: URLSession
    init(session: URLSession = URLSession(configuration: .ephemeral)) { self.session = session }

    static func manifestURL(_ input: String) throws -> URL {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "stremio://", with: "https://")
        guard let url = URL(string: value), url.scheme == "https", url.host != nil,
              url.user == nil, url.password == nil, url.lastPathComponent == "manifest.json", url.fragment == nil else {
            throw APIError.message("Paste the complete HTTPS AIOStreams install link ending in manifest.json.")
        }
        return url
    }

    static func streamURL(manifest: URL, videoID: String) throws -> URL {
        guard !videoID.isEmpty, !videoID.contains("/"), !videoID.contains("?"), !videoID.contains("#") else { throw APIError.badResponse }
        return manifest.deletingLastPathComponent().appendingPathComponent("stream").appendingPathComponent("series").appendingPathComponent(videoID + ".json")
    }

    func validateManifest(_ input: String) async throws {
        let url = try Self.manifestURL(input)
        let (data, response) = try await session.data(from: url)
        try CatalogAPI.validate(response)
        struct Manifest: Decodable { var id: String; var name: String; var resources: [Resource]
            enum Resource: Decodable { case name(String), object(String)
                init(from decoder: Decoder) throws {
                    let c = try decoder.singleValueContainer()
                    if let name = try? c.decode(String.self) { self = .name(name) }
                    else { struct R: Decodable { var name: String }; self = .object(try c.decode(R.self).name) }
                }
                var value: String { switch self { case .name(let s), .object(let s): s } }
            }
        }
        let manifest = try JSONDecoder().decode(Manifest.self, from: data)
        guard manifest.resources.contains(where: { $0.value == "stream" }) else { throw APIError.message("This addon does not provide playback streams.") }
    }

    func streams(videoID: String, manifest: URL? = nil) async throws -> [StreamCandidate] {
        guard let secret = manifest?.absoluteString ?? SourceCredentials.load() else { throw APIError.message("Add your configured AIOStreams manifest in Settings → Playback sources first. Enable TorBox in AIOStreams.") }
        let url = try Self.streamURL(manifest: Self.manifestURL(secret), videoID: videoID)
        // Configured addon URLs and signed playback links must never enter a disk cache.
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        try CatalogAPI.validate(response)
        return try Self.decode(data)
    }

    static func decode(_ data: Data) throws -> [StreamCandidate] {
        struct Response: Decodable { var streams: [Stream] }
        struct Stream: Decodable {
            struct Hints: Decodable {
                struct Headers: Decodable { var request: [String: String]? }
                var proxyHeaders: Headers?; var filename: String?; var videoHash: String?; var videoSize: Int64?
                enum CodingKeys: String, CodingKey { case proxyHeaders, filename, videoHash, videoSize }
                init(from decoder: Decoder) throws {
                    let c = try decoder.container(keyedBy: CodingKeys.self)
                    proxyHeaders = try c.decodeIfPresent(Headers.self, forKey: .proxyHeaders)
                    filename = try c.decodeIfPresent(String.self, forKey: .filename)
                    videoHash = try c.decodeIfPresent(String.self, forKey: .videoHash)
                    if let number = try? c.decode(Int64.self, forKey: .videoSize) { videoSize = number }
                    else if let text = try? c.decode(String.self, forKey: .videoSize) { videoSize = Int64(text) }
                }
            }
            var url: String?; var name: String?; var title: String?; var description: String?
            var subtitles: [StreamSubtitle]?; var behaviorHints: Hints?
        }
        let response = try JSONDecoder().decode(Response.self, from: data)
        var seen: Set<URL> = []
        let streams = response.streams.compactMap { row -> StreamCandidate? in
            guard let value = row.url, let url = URL(string: value), url.scheme == "https", url.host != nil, seen.insert(url).inserted else { return nil }
            return StreamCandidate(url: url, title: [row.name, row.description ?? row.title].compactMap { $0 }.joined(separator: " · "),
                subtitles: (row.subtitles ?? []).filter { $0.url.scheme == "https" }, headers: row.behaviorHints?.proxyHeaders?.request ?? [:], filename: row.behaviorHints?.filename, videoHash: row.behaviorHints?.videoHash, videoSize: row.behaviorHints?.videoSize, providerName: row.name, providerDescription: row.description ?? row.title)
        }
        guard !streams.isEmpty else { throw APIError.emptyPlayback }
        let preferred = PlaybackPreferences.audioLanguage()
        func rank(_ source: StreamCandidate) -> Int {
            let metadata = source.title + " " + (source.filename ?? "")
            let languageRank = TrackLanguage.matches(nil, name: metadata, preferred: preferred) ? 0 : 1
            return (source.hasMediaExtension ? 0 : 2) + languageRank
        }
        return streams.enumerated().sorted { rank($0.element) == rank($1.element) ? $0.offset < $1.offset : rank($0.element) < rank($1.element) }.map(\.element)
    }
}

enum SourceCredentials {
    private static let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.alilui.animebox.aiostreams", kSecAttrAccount as String: "manifest"]
    static func save(_ value: String) throws {
        _ = try AIOStreamsClient.manifestURL(value)
        let attributes: [String: Any] = [kSecValueData as String: Data(value.utf8), kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let result = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if result == errSecItemNotFound {
            guard SecItemAdd(query.merging(attributes) { _, b in b } as CFDictionary, nil) == errSecSuccess else { throw APIError.message("Could not save the source link in Keychain.") }
        } else if result != errSecSuccess { throw APIError.message("Could not update the source link in Keychain.") }
    }
    static func load() -> String? {
        var q = query; q[kSecReturnData as String] = true; q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func delete() { SecItemDelete(query as CFDictionary) }
}
