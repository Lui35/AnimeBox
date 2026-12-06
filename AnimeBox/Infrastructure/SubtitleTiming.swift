import Foundation
import CryptoKit

struct SubtitleTiming: Codable, Equatable {
    var offset: Double = 0
    var rate: Double = 1
    /// Positive offset displays text later; rate handles uniform drift between release clocks.
    func subtitleTime(at videoTime: Double) -> Double { (videoTime - offset) / rate }
    static func aligning(subtitleTime: Double, videoTime: Double) -> Self {
        Self(offset: videoTime - subtitleTime)
    }
    static func aligning(first: Anchor, second: Anchor) -> Self? {
        let span = second.subtitleTime - first.subtitleTime
        guard span >= 60, second.videoTime - first.videoTime >= 60 else { return nil }
        let rate = (second.videoTime - first.videoTime) / span
        guard rate.isFinite, (0.9...1.1).contains(rate) else { return nil }
        return Self(offset: first.videoTime - first.subtitleTime * rate, rate: rate)
    }
    struct Anchor { var subtitleTime: Double; var videoTime: Double }
    var isValid: Bool { offset.isFinite && abs(offset) <= 3600 && rate.isFinite && (0.9...1.1).contains(rate) }
}

enum SubtitleTimingStore {
    static func selectionKey(episode: String, release: String?) -> String {
        "subtitle.selection." + SHA256.hash(data: try! JSONEncoder().encode([episode, release ?? "local"])).map { String(format: "%02x", $0) }.joined()
    }
    static func selected(episode: String, release: String?, defaults: UserDefaults = .standard) -> String? {
        defaults.string(forKey: selectionKey(episode: episode, release: release))
    }
    static func select(_ id: String, episode: String, release: String?, defaults: UserDefaults = .standard) {
        defaults.set(id, forKey: selectionKey(episode: episode, release: release))
    }
    static func key(episode: String, release: String?, subtitle: String) -> String {
        let data = try! JSONEncoder().encode([episode, release ?? "local", subtitle])
        return "subtitle.timing." + SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
    static func load(episode: String, release: String?, subtitle: String, defaults: UserDefaults = .standard) -> SubtitleTiming {
        guard let data = defaults.data(forKey: key(episode: episode, release: release, subtitle: subtitle)),
              let value = try? JSONDecoder().decode(SubtitleTiming.self, from: data), value.isValid else { return .init() }
        return value
    }
    static func save(_ value: SubtitleTiming, episode: String, release: String?, subtitle: String, defaults: UserDefaults = .standard) {
        guard value.isValid else { return }
        defaults.set(try? JSONEncoder().encode(value), forKey: key(episode: episode, release: release, subtitle: subtitle))
    }
}
