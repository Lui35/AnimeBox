import Foundation

enum PlaybackPreferences {
    static func audioLanguage(defaults: UserDefaults = .standard) -> String { defaults.string(forKey: "playback.audioLanguage") ?? "ja" }
    static func subtitleLanguage(defaults: UserDefaults = .standard) -> String { defaults.string(forKey: "playback.subtitleLanguage") ?? "ar" }
    static var subtitleAddonEnabled: Bool { UserDefaults.standard.object(forKey: "playback.subtitleAddonEnabled") as? Bool ?? true }
}

enum TrackLanguage {
    static func normalized(_ value: String?) -> String? {
        guard let value else { return nil }
        let first = value.lowercased().replacingOccurrences(of: "_", with: "-").split(separator: "-").first.map(String.init) ?? ""
        switch first {
        case "ja", "jpn", "jp", "japanese", "日本語": return "ja"
        case "ar", "ara", "arabic", "العربية": return "ar"
        case "en", "eng", "english": return "en"
        case "", "und", "auto", "off": return nil
        default: return first.count == 2 ? first : nil
        }
    }
    static func matches(_ code: String?, name: String = "", preferred: String) -> Bool {
        guard let preferred = normalized(preferred) else { return false }
        if let language = normalized(code) { return language == preferred }
        let pattern: String
        switch preferred {
        case "ja": pattern = #"(?i)(?:\bjapanese\b|\bjpn\b|\bjp\b|日本語|🇯🇵)"#
        case "ar": pattern = #"(?i)(?:\barabic\b|\bara\b|العربية|عربي|🇸🇦)"#
        case "en": pattern = #"(?i)(?:\benglish\b|\beng\b|🇬🇧|🇺🇸)"#
        default: return false
        }
        return name.range(of: pattern, options: .regularExpression) != nil
    }
    static func name(_ code: String) -> String {
        switch normalized(code) { case "ja": "Japanese"; case "ar": "Arabic"; case "en": "English"; default: code.uppercased() }
    }
}
