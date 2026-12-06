import Foundation

struct SubtitleProviderResult: Sendable {
    var id: String
    var name: String
    var tracks: [StreamSubtitle]
    var failed: Bool
}

struct SubtitleProviderStatus: Identifiable {
    var id: String
    var name: String
    var count: Int?
    var failed = false
    var label: String { failed ? "Unavailable" : count.map { "\($0) results" } ?? "Searching…" }
}
