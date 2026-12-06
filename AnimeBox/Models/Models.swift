import Foundation

enum LibraryCategory: String, CaseIterable, Codable, Identifiable, Hashable, Sendable {
    case favorites = "0"
    case watched = "1"
    case watchLater = "2"
    case watchingNow = "3"
    case paused = "4"
    case dropped = "5"
    case rewatching = "6"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .favorites: "Favorites"
        case .watched: "Completed"
        case .watchLater: "Planning"
        case .watchingNow: "Watching"
        case .paused: "Paused"
        case .dropped: "Dropped"
        case .rewatching: "Rewatching"
        }
    }

    var listOrder: Int { Self.trackingCases.firstIndex(of: self) ?? 6 }
    static let trackingCases: [Self] = [.watchingNow, .watchLater, .watched, .paused, .dropped, .rewatching]

    var icon: String {
        switch self {
        case .favorites: "heart.fill"
        case .watched: "checkmark.circle.fill"
        case .watchLater: "clock.fill"
        case .watchingNow: "play.circle.fill"
        case .paused: "pause.circle.fill"
        case .dropped: "xmark.circle.fill"
        case .rewatching: "arrow.clockwise.circle.fill"
        }
    }
}

struct Anime: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var image: String?
    var status: String?
    var year: String?
    var keywords: String?
    var day: String?
    var latestEpisodeName: String?
    var titleEnglish: String? = nil
    var titleRomaji: String? = nil
    var titleNative: String? = nil
    var format: String? = nil
    var genres: [String]? = nil
    var totalEpisodes: Int? = nil
    var popularity: Int? = nil
    var airingStatus: String? = nil

    var imageURL: URL? { image.flatMap(URL.init(string:)) }
    var isCompleted: Bool {
        guard let status else { return false }
        if status.contains("مستمر") || status.localizedCaseInsensitiveContains("ongoing") { return false }
        return status.contains("مكتمل") || status.localizedCaseInsensitiveContains("complete")
            || status.localizedCaseInsensitiveContains("finished")
    }
    var subtitle: String { [year, status].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " • ") }

    enum CodingKeys: String, CodingKey {
        case id, name, image, status, year, keywords, day
        case titleEnglish, titleRomaji, titleNative, format, genres, totalEpisodes, popularity, airingStatus
        case latestEpisodeName = "epName"
    }

    init(id: String, name: String, image: String? = nil, status: String? = nil, year: String? = nil, keywords: String? = nil, day: String? = nil, latestEpisodeName: String? = nil) {
        self.id = id
        self.name = name
        self.image = image
        self.status = status
        self.year = year
        self.keywords = keywords
        self.day = day
        self.latestEpisodeName = latestEpisodeName
    }
}

struct NamedValue: Codable, Hashable, Sendable { let name: String }

struct Episode: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var image170: String?
    var image300: String?
    var filer: String?
    var enableComment: String?

    var imageURL: URL? { (image300 ?? image170).flatMap(URL.init(string:)) }

    var isFiller: Bool {
        let value = (filer ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        if value.isEmpty || ["0", "false", "no", "canon", "canonical"].contains(value) {
            return false
        }
        return value == "1" || value == "true" || value == "yes"
            || value.contains("filler") || value.contains("فلر")
    }

    var displayTitle: String { episodeNumber.map { "Episode \($0)" } ?? name }

    var episodeTypeLabel: String { filer == nil ? "Episode" : (isFiller ? "Filler" : "Canon") }

    /// AniList stores aggregate progress rather than individual episode IDs.
    /// Legacy episode titles include the episode number in Arabic or Latin digits.
    var episodeNumber: Int? {
        if let key = EpisodeKey(id) { return key.number }
        let latinDigits = name.unicodeScalars.map { scalar -> Character in
            if let value = scalar.properties.numericValue,
               value.rounded() == value,
               (0...9).contains(value) {
                return Character(String(Int(value)))
            }
            return Character(String(scalar))
        }
        let groups = String(latinDigits).split { !$0.isNumber }
        return groups.compactMap { Int($0) }.last
    }
}

struct EpisodeWatchRecord: Codable, Hashable, Sendable {
    var animeID: String
    var episodeNumber: Int
}

extension Array where Element == Episode {
    /// Detail responses are ordered newest-first, so the next chronological
    /// episode is the item immediately before the current one.
    func nextEpisode(after episode: Episode, skippingFillers: Bool = false) -> Episode? {
        guard let index = firstIndex(where: { $0.id == episode.id }), index > startIndex else { return nil }
        return self[..<index].reversed().first { !skippingFillers || !$0.isFiller } ?? self[index - 1]
    }
}

struct AnimeSummary: Codable, Hashable, Sendable {
    var age: String?
    var rank: String?
    var relatedID: String?
}

struct AnimeMoreDetails: Codable, Hashable, Sendable {
    var story: String?
    var genres: String?
}

struct RemoteSettings: Codable, Hashable, Sendable {
    var version: String?
    var EnablePurchase: String?
    var EnableDownload: String?
    var HidePlayButton: String?
    var AdType: String?
    var mm: String?
    var showPurchaseButtonForRigserUserOnly: String?
}

struct AnimeDetail: Hashable, Sendable {
    var summary: AnimeSummary?
    var more: AnimeMoreDetails?
    var episodes: [Episode]
    var settings: RemoteSettings?
    var information: SeriesInformation? = nil
}

struct NewsItem: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var title: String
    var image: String?
    var content: String?
    var count: String?
    var sh: String?
    var url: String?

    var imageURL: URL? { image.flatMap(URL.init(string:)) }
}

struct AnimeComment: Codable, Identifiable, Hashable, Sendable {
    var id: String { commentID ?? UUID().uuidString }
    var commentID: String?
    var content: String?
    var username: String?
    var userImage: String?
    var time: String?
    var likes: String?
    var dislikes: String?
    var userID: String?
}

struct UserSession: Codable, Hashable, Sendable {
    var userID: String
    var uniqID: String
    var username: String
    var email: String
    var profilePicture: String?
    var subscribe: String?
}

struct PlaybackSource: Hashable, Sendable {
    var url: URL
    var note: String?
}

struct APIEnvelope<T: Decodable>: Decodable { let result: T }

struct DetailEnvelope: Decodable {
    var mainResult: [AnimeSummary]?
    var result: [Episode]
    var SettingsResult: RemoteSettings?
}

struct NewContentEnvelope: Decodable {
    var result2: [Anime]?
}

struct SeriesInformation: Hashable, Sendable {
    var format: String?
    var duration: Int?
    var studios: [String]
    var nextEpisode: Int?
    var nextAiringAt: Int?
    var source: String
}
