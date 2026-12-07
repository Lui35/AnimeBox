import Combine
import Foundation
import Security

struct InstalledAddon: Codable, Equatable, Identifiable, Sendable {
    enum Kind: String, Codable, Sendable { case playback, subtitles, metadata }
    var id: String
    var name: String
    var kind: Kind
    var enabled: Bool
    var customManifest = false
    var isBuiltIn: Bool { AddonConfiguration.builtIns.contains { $0.id == id } }
}

struct SubtitleProvider: Identifiable, Sendable {
    var id: String
    var name: String
    var manifest: URL
}

enum AddonConfiguration {
    static let storageKey = "addons.installed.v1"
    static let aioID = "aiostreams"
    static let metadataID = "aiometadata"
    static let openSubtitlesID = "opensubtitles-v3"
    static let subSenseID = "subsense"
    static let openSubtitlesPlusID = "opensubtitles-v3plus"
    static let importedID = "imported-subtitles"
    static var builtIns: [InstalledAddon] { [
        .init(id: aioID, name: "AIOStreams", kind: .playback, enabled: true),
        .init(id: openSubtitlesID, name: "OpenSubtitles v3", kind: .subtitles, enabled: true),
        .init(id: subSenseID, name: "SubSense", kind: .subtitles, enabled: true),
        .init(id: openSubtitlesPlusID, name: "OpenSubtitles v3+", kind: .subtitles, enabled: true),
        .init(id: metadataID, name: "AIO Metadata", kind: .metadata, enabled: false)
    ] }
    static func defaultManifest(_ id: String) -> URL? {
        if id == openSubtitlesID { return SubtitleAddons.defaultManifest }
        if id == openSubtitlesPlusID { return URL(string: "https://opensubtitles.stremio.homes/ar%7Cen%7Cja/ai-translated=false%7Cfrom=all%7Cauto-adjustment=false/manifest.json")! }
        if id == subSenseID {
            let configuration = #"{"languages":["ara","eng","jpn"],"maxSubtitles":25,"keepAss":false}"#
            let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
            return URL(string: "https://subsense.nepiraw.com/" + configuration.addingPercentEncoding(withAllowedCharacters: allowed)! + "/manifest.json")
        }
        return nil
    }
    static func snapshot(defaults: UserDefaults = .standard, legacyManifest: String? = SubtitleAddonCredentials.load()) -> [InstalledAddon] {
        if let data = defaults.data(forKey: storageKey), var values = try? JSONDecoder().decode([InstalledAddon].self, from: data) {
            for value in builtIns where !values.contains(where: { $0.id == value.id }) { values.append(value) }
            return values
        }
        let oldEnabled = defaults.object(forKey: "playback.subtitleAddonEnabled") as? Bool ?? true
        var values = builtIns.map { value -> InstalledAddon in
            var value = value
            if value.kind == .subtitles { value.enabled = oldEnabled }
            return value
        }
        if let legacyManifest, let url = try? SubtitleAddons.manifestURL(legacyManifest), url != SubtitleAddons.defaultManifest {
            values[1].enabled = false
            values.append(.init(id: importedID, name: "Imported subtitle add-on", kind: .subtitles, enabled: oldEnabled, customManifest: true))
        }
        return values
    }
    static func manifest(for addon: InstalledAddon) -> URL? {
        if addon.id == aioID { return SourceCredentials.load().flatMap { try? AIOStreamsClient.manifestURL($0) } }
        if addon.customManifest {
            let value = AddonSecrets.load(addon.id) ?? (addon.id == importedID ? SubtitleAddonCredentials.load() : nil)
            return value.flatMap { try? SubtitleAddons.manifestURL($0) }
        }
        return defaultManifest(addon.id)
    }
    static var enabledSubtitleProviders: [SubtitleProvider] {
        snapshot().compactMap { addon in
            guard addon.enabled, addon.kind == .subtitles, let manifest = manifest(for: addon) else { return nil }
            return .init(id: addon.id, name: addon.name, manifest: manifest)
        }
    }
    static var playbackEnabled: Bool { snapshot().first { $0.id == aioID }?.enabled ?? true }
}

@MainActor final class AddonStore: ObservableObject {
    static let shared = AddonStore()
    @Published private(set) var installed: [InstalledAddon]
    private(set) var metadataManifest: URL?
    private let defaults: UserDefaults
    private let saveSecret: (String, String) throws -> Void
    private let deleteSecret: (String) -> Void
    init(defaults: UserDefaults = .standard, legacyManifest: String? = SubtitleAddonCredentials.load(),
         saveSecret: @escaping (String, String) throws -> Void = { try AddonSecrets.save($0, id: $1) },
         deleteSecret: @escaping (String) -> Void = AddonSecrets.delete) {
        self.saveSecret = saveSecret; self.deleteSecret = deleteSecret
        self.defaults = defaults; installed = AddonConfiguration.snapshot(defaults: defaults, legacyManifest: legacyManifest)
        persist()
    }
    func setEnabled(_ id: String, _ enabled: Bool) {
        guard let index = installed.firstIndex(where: { $0.id == id }) else { return }
        installed[index].enabled = enabled
        if enabled, installed[index].kind == .metadata { selectMetadata(id) }
        persist()
    }
    func install(_ manifest: AddonManifest, at url: URL, draft: InstalledAddon) async throws {
        let existing = installed.first { AddonConfiguration.manifest(for: $0) == url }
        if existing?.kind == .playback {
            throw APIError.message("Use the AIOStreams row to manage playback sources.")
        }
        var item = existing ?? draft
        if manifest.supportsAnimeMetadata {
            item.kind = .metadata
            let name = manifest.name ?? "Metadata add-on"
            if name.lowercased().filter(\.isLetter) == "aiometadata",
               let setup = installed.first(where: { $0.id == AddonConfiguration.metadataID && !$0.customManifest }) {
                item = setup
            } else {
                item.name = name
            }
        } else {
            try await SubtitleAddons(session: URLSession(configuration: .ephemeral)).validate(url)
            item.name = manifest.name ?? "Subtitle add-on"
        }
        item.enabled = true
        try save(item, manifest: url.absoluteString)
    }

    func save(_ addon: InstalledAddon, manifest: String) throws {
        _ = try SubtitleAddons.manifestURL(manifest)
        try saveSecret(manifest, addon.id)
        var value = addon; value.customManifest = true
        value.name = String(value.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        if value.name.isEmpty { value.name = "Subtitle add-on" }
        if value.kind == .metadata, !addon.customManifest {
            value.enabled = true
        }
        if let index = installed.firstIndex(where: { $0.id == value.id }) { installed[index] = value }
        else { installed.append(value) }
        if value.kind == .metadata, value.enabled { selectMetadata(value.id) }
        persist()
    }
    func restoreDefault(_ id: String) {
        guard AddonConfiguration.defaultManifest(id) != nil, let index = installed.firstIndex(where: { $0.id == id }) else { return }
        deleteSecret(id); installed[index].customManifest = false; persist()
    }
    func remove(_ id: String) {
        guard !installed.contains(where: { $0.id == id && $0.isBuiltIn }) else { return }
        if id == AddonConfiguration.importedID { SubtitleAddonCredentials.reset() }
        deleteSecret(id); installed.removeAll { $0.id == id }; persist()
    }
    private func selectMetadata(_ id: String) {
        for index in installed.indices where installed[index].kind == .metadata && installed[index].id != id {
            installed[index].enabled = false
        }
    }
    private func persist() {
        metadataManifest = installed.first { $0.kind == .metadata && $0.enabled }
            .flatMap { AddonConfiguration.manifest(for: $0) }
        defaults.set(try? JSONEncoder().encode(installed), forKey: AddonConfiguration.storageKey)
    }
}

enum AddonSecrets {
    private static func query(_ id: String) -> [String: Any] { [kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.alilui.animebox.addons", kSecAttrAccount as String: id] }
    static func save(_ value: String, id: String) throws {
        let attributes: [String: Any] = [kSecValueData as String: Data(value.utf8), kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let q = query(id); let status = SecItemUpdate(q as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            guard SecItemAdd(q.merging(attributes) { _, value in value } as CFDictionary, nil) == errSecSuccess else { throw APIError.message("Could not save this add-on in Keychain.") }
        } else if status != errSecSuccess { throw APIError.message("Could not update this add-on.") }
    }
    static func load(_ id: String) -> String? {
        var q = query(id); q[kSecReturnData as String] = true; q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func delete(_ id: String) { SecItemDelete(query(id) as CFDictionary) }
}
