import Foundation

struct ListEntryDetails: Codable, Hashable, Sendable {
    var score: Int = 0
    var notes: String = ""
    var repeatCount: Int = 0
    var priority: Int = 0
    var isPrivate: Bool = false
    var hiddenFromStatusLists: Bool = false
    var customLists: [String] = []
    var startedAt: ListDate = .init()
    var completedAt: ListDate = .init()
    var createdAt: Int? = nil
    var updatedAt: Int? = nil

    var syncFields: Self {
        var value = self
        value.createdAt = nil; value.updatedAt = nil
        value.customLists = Array(Set(customLists)).sorted()
        return value
    }
}

struct ListDate: Codable, Hashable, Sendable {
    var year: Int? = nil
    var month: Int? = nil
    var day: Int? = nil
    init(year: Int? = nil, month: Int? = nil, day: Int? = nil) { self.year = year; self.month = month; self.day = day }
    init(_ date: Date) {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        year = c.year; month = c.month; day = c.day
    }
    var date: Date? {
        guard let year else { return nil }
        return Calendar.current.date(from: DateComponents(year: year, month: month ?? 1, day: day ?? 1))
    }
    var variables: [String: Any] { ["year": year as Any? ?? NSNull(), "month": month as Any? ?? NSNull(), "day": day as Any? ?? NSNull()] }
}

enum LibrarySort: String, CaseIterable, Identifiable {
    case title, romaji, native, score, progress, repeatCount, priority, updated, added, started, finished, popularity, mediaID, status
    var id: String { rawValue }
    var title: String {
        switch self {
        case .title: "Title · English"
        case .romaji: "Title · Romaji"
        case .native: "Title · Native"
        case .score: "My score"
        case .progress: "Episode progress"
        case .repeatCount: "Rewatch count"
        case .priority: "Priority"
        case .updated: "Last updated"
        case .added: "Date added"
        case .started: "Start date"
        case .finished: "Finish date"
        case .popularity: "Popularity"
        case .mediaID: "AniList ID"
        case .status: "List status"
        }
    }
    func sorted(_ anime: [Anime], details: [String: ListEntryDetails], categories: [String: LibraryCategory], progress: [String: Int], descending: Bool) -> [Anime] {
        func text(_ a: Anime) -> String {
            switch self {
            case .romaji: a.titleRomaji ?? a.name
            case .native: a.titleNative ?? a.name
            default: a.titleEnglish ?? a.name
            }
        }
        func number(_ a: Anime) -> Double? {
            let d = details[a.id] ?? .init()
            switch self {
            case .score: return d.score > 0 ? Double(d.score) : nil
            case .progress: return Double(progress[a.id] ?? 0)
            case .repeatCount: return Double(d.repeatCount)
            case .priority: return Double(d.priority)
            case .updated: return d.updatedAt.map(Double.init)
            case .added: return d.createdAt.map(Double.init)
            case .started: return d.startedAt.date?.timeIntervalSince1970
            case .finished: return d.completedAt.date?.timeIntervalSince1970
            case .popularity: return a.popularity.map(Double.init)
            case .mediaID: return Double(a.id)
            case .status: return categories[a.id].map { Double($0.listOrder) }
            default: return nil
            }
        }
        return anime.sorted { a, b in
            if [.title, .romaji, .native].contains(self) {
                let order = text(a).localizedStandardCompare(text(b))
                if order != .orderedSame { return descending ? order == .orderedDescending : order == .orderedAscending }
            } else {
                let x = number(a), y = number(b)
                if x != y {
                    guard let x else { return false }
                    guard let y else { return true }
                    return descending ? x > y : x < y
                }
            }
            let order = a.name.localizedStandardCompare(b.name)
            return order == .orderedSame ? a.id < b.id : order == .orderedAscending
        }
    }
}

struct LibraryFilters: Equatable {
    var format = "All"
    var year = "All"
    var genre = "All"
    var airingStatus = "All"
    var minimumScore = 0
    var isActive: Bool { self != Self() }
    func includes(_ anime: Anime, details: ListEntryDetails) -> Bool {
        (format == "All" || anime.format == format)
        && (year == "All" || anime.year == year)
        && (genre == "All" || anime.genres?.contains(genre) == true)
        && (airingStatus == "All" || anime.airingStatus == airingStatus)
        && details.score >= minimumScore
    }
}
