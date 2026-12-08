import Foundation

struct IntroDBIdentity: Hashable {
    let imdbID: String
    var season: Int? = nil
    var episode: Int? = nil

    func request(base: URL) -> URLRequest? {
        guard imdbID.range(of: #"^tt[0-9]+$"#, options: .regularExpression) != nil,
              var url = URLComponents(url: base.appendingPathComponent("segments"), resolvingAgainstBaseURL: false)
        else { return nil }
        url.queryItems = [.init(name: "imdb_id", value: imdbID)]
        switch (season, episode) {
        case let (season?, episode?) where season > 0 && episode > 0:
            url.queryItems?.append(contentsOf: [.init(name: "season", value: String(season)), .init(name: "episode", value: String(episode))])
        case (nil, nil):
            url.queryItems?.append(.init(name: "is_movie", value: "true"))
        default:
            return nil
        }
        return url.url.map { URLRequest(url: $0, timeoutInterval: 8) }
    }
}

enum PlaybackSegmentKind: String, CaseIterable {
    case recap, intro, outro, postCredits = "post_credits"

    var buttonLabel: String {
        switch self {
        case .recap: "Skip Recap"
        case .intro: "Skip Intro"
        case .outro: "Skip Credits"
        case .postCredits: ""
        }
    }

    init?(chapter: String) {
        let words = chapter.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        let title = words.filter { Int($0) == nil }.joined(separator: " ")
        switch title {
        case "recap", "previously", "previously on", "previous episode recap": self = .recap
        case "intro", "opening", "opening credits", "opening theme", "op": self = .intro
        case "outro", "ending", "ending theme", "credits", "end credits", "closing credits", "ed": self = .outro
        case "post credits", "post credits scene", "after credits", "mid credits", "stinger": self = .postCredits
        default: return nil
        }
    }
}

struct PlaybackChapter {
    let title: String
    let start: Double
}

struct IntroDBSegments: Decodable {
    struct Range: Decodable {
        let start: Double
        let end: Double

        init(start: Double, end: Double) {
            self.start = start
            self.end = end
        }

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            if let start = try? fields.decode(Double.self, forKey: .startSeconds),
               let end = try? fields.decode(Double.self, forKey: .endSeconds) {
                self.init(start: start, end: end)
            } else {
                self.init(start: try fields.decode(Double.self, forKey: .startMilliseconds) / 1000,
                          end: try fields.decode(Double.self, forKey: .endMilliseconds) / 1000)
            }
        }

        private enum CodingKeys: String, CodingKey {
            case startSeconds = "start_sec", endSeconds = "end_sec"
            case startMilliseconds = "start_ms", endMilliseconds = "end_ms"
        }

        func validated(duration: Double, source: String) -> IntroSkipInterval? {
            guard [start, end, duration].allSatisfy(\.isFinite), duration > 0,
                  start >= 0, end > start, end <= duration + 0.25, start < duration else { return nil }
            return .init(start: start, end: min(end, duration), referenceDuration: duration, provider: source)
        }
    }

    var imdbID: String?
    var season: Int?
    var episode: Int?
    var isMovie: Bool?
    var ranges: [PlaybackSegmentKind: Range] = [:]

    init() {}

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        imdbID = try fields.decodeIfPresent(String.self, forKey: .imdbID)
        season = try fields.decodeIfPresent(Int.self, forKey: .season)
        episode = try fields.decodeIfPresent(Int.self, forKey: .episode)
        isMovie = try fields.decodeIfPresent(Bool.self, forKey: .isMovie)
        for (kind, key, absent) in [(PlaybackSegmentKind.recap, CodingKeys.recap, CodingKeys.noRecap),
                                     (.intro, .intro, .noIntro), (.outro, .outro, .noOutro), (.postCredits, .postCredits, nil)] {
            if let absent, (try? fields.decode(Bool.self, forKey: absent)) == true { continue }
            ranges[kind] = try? fields.decode(Range.self, forKey: key)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case imdbID = "imdb_id", isMovie = "is_movie", season, episode, recap, intro, outro
        case postCredits = "post_credits", noIntro = "no_intro", noRecap = "no_recap", noOutro = "no_outro"
    }

    func matches(_ identity: IntroDBIdentity) -> Bool {
        guard imdbID == identity.imdbID, isMovie == (identity.season == nil) else { return false }
        return identity.season == nil || (season == identity.season && episode == identity.episode)
    }

    func playbackIntervals(duration: Double, chapters: [PlaybackChapter]) -> [PlaybackSegmentKind: IntroSkipInterval] {
        var items = ranges.compactMapValues { $0.validated(duration: duration, source: "IntroDB") }
        var chapterKinds: Set<PlaybackSegmentKind> = []
        for (index, chapter) in chapters.enumerated() {
            guard let kind = PlaybackSegmentKind(chapter: chapter.title), !chapterKinds.contains(kind) else { continue }
            let end = index + 1 < chapters.count ? chapters[index + 1].start : duration
            if let interval = Range(start: chapter.start, end: end).validated(duration: duration, source: "File chapters") {
                items[kind] = interval
                chapterKinds.insert(kind)
            }
        }
        if let outro = items[.outro], let postCredits = items[.postCredits], postCredits.start < outro.end {
            items[.outro] = Range(start: outro.start, end: postCredits.start).validated(duration: duration, source: outro.provider)
        }
        return items
    }
}

actor IntroDBClient {
    static let defaultEndpoint = "https://api.introdb.app"
    private let session: URLSession
    private var cache: [URL: (Date, IntroDBSegments)] = [:]

    init(session: URLSession) { self.session = session }

    func segments(for identity: IntroDBIdentity, endpoint: String) async throws -> IntroDBSegments {
        guard let base = URLComponents(string: endpoint.trimmingCharacters(in: .whitespacesAndNewlines)),
              base.scheme == "https", base.host != nil, base.user == nil, base.password == nil,
              base.query == nil, base.fragment == nil, let url = base.url,
              let request = identity.request(base: url), let key = request.url else { throw APIError.badResponse }
        if let (date, value) = cache[key], Date().timeIntervalSince(date) < 3600 { return value }
        let (data, response) = try await session.data(for: request)
        try CatalogAPI.validate(response)
        let result = try JSONDecoder().decode(IntroDBSegments.self, from: data)
        guard result.matches(identity) else { throw APIError.badResponse }
        try Task.checkCancellation()
        if cache.count >= 256, let oldest = cache.min(by: { $0.value.0 < $1.value.0 })?.key { cache[oldest] = nil }
        cache[key] = (Date(), result)
        return result
    }
}
