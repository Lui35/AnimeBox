import SwiftUI
import UIKit
import WebKit

struct AddonManagerView: View {
    @ObservedObject var store: AddonStore
    @State private var showingAIO = false
    @State private var editing: InstalledAddon?
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                Text("Installed").font(.headline).foregroundStyle(CloudTheme.muted)
                ForEach(store.installed) { addon in
                    HStack(spacing: 12) {
                        Button {
                            if addon.kind == .playback { showingAIO = true } else { editing = addon }
                        } label: {
                            HStack(spacing: 12) {
                                artwork(for: addon)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(addon.name).font(.headline).foregroundStyle(.white)
                                    Text(detail(for: addon))
                                        .font(.caption).foregroundStyle(CloudTheme.muted)
                                }
                                Spacer(minLength: 4)
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold)).foregroundStyle(CloudTheme.muted)
                            }
                            .frame(minHeight: 52)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Configure \(addon.name)")

                        Toggle(addon.name, isOn: Binding(
                            get: { store.installed.first { $0.id == addon.id }?.enabled ?? false },
                            set: { enabled in
                                if enabled && addon.kind == .metadata && !addon.customManifest { editing = addon }
                                else { store.setEnabled(addon.id, enabled) }
                            }
                        ))
                        .labelsHidden()
                        .frame(minHeight: 44)
                        .accessibilityLabel("Enable \(addon.name)")
                    }
                    .padding(12)
                    .cloudPanel()
                }
                Button("Add add-on", systemImage: "plus.circle") {
                    editing = .init(id: UUID().uuidString, name: "Add add-on", kind: .subtitles, enabled: true)
                }
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)
            }
            .padding(16)
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
        }
        .background { CloudBackground() }
        .tint(CloudTheme.cyan)
        .navigationTitle("Add-ons").navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingAIO) { PlaybackSourceSetupView() }
        .sheet(item: $editing) { addon in ManifestAddonEditor(store: store, addon: addon) }
    }
    private func detail(for addon: InstalledAddon) -> String {
        if addon.kind == .playback {
            return SourceCredentials.load() == nil ? "Playback · Setup required" : "Playback"
        }
        if addon.kind == .metadata {
            return addon.customManifest ? "Posters & ratings" : "Posters & ratings · Setup required"
        }
        return "Subtitles"
    }

    private func artwork(for addon: InstalledAddon) -> some View {
        let asset: String? = switch addon.id {
        case AddonConfiguration.aioID: "AddonAIOStreams"
        case AddonConfiguration.openSubtitlesID: "AddonOpenSubtitles"
        case AddonConfiguration.subSenseID: "AddonSubSense"
        case AddonConfiguration.openSubtitlesPlusID: "AddonOpenSubtitlesPlus"
        default: nil
        }
        return AddonArtwork(manifest: AddonConfiguration.manifest(for: addon), asset: asset, kind: addon.kind)
    }
}

private struct AddonArtwork: View {
    var manifest: URL?
    var asset: String?
    var kind: InstalledAddon.Kind
    @State private var remoteLogo: UIImage?
    @State private var svg: Data?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12).fill(CloudTheme.ink)
            if let svg {
                AddonSVGLogo(data: svg).padding(5)
            } else if let logo = remoteLogo ?? asset.flatMap({ UIImage(named: $0) }) {
                Image(uiImage: logo).resizable().scaledToFit().padding(5)
            } else {
                Image(systemName: icon).foregroundStyle(CloudTheme.cyan)
            }
        }
        .frame(width: 52, height: 52)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityHidden(true)
        .task(id: manifest) {
            remoteLogo = nil
            svg = nil
            guard let manifest, let logo = try? await AddonMetadataClient.shared.logo(manifest),
                  !Task.isCancelled else { return }
            switch logo {
            case .bitmap(let image): remoteLogo = image
            case .svg(let data): svg = data
            }
        }
    }

    private var icon: String {
        switch kind {
        case .playback: "play.rectangle.fill"
        case .subtitles: "captions.bubble.fill"
        case .metadata: "photo.stack.fill"
        }
    }
}

private struct AddonSVGLogo: UIViewRepresentable {
    let data: Data

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.backgroundColor = .clear
        view.scrollView.isScrollEnabled = false
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        guard context.coordinator.data != data else { return }
        context.coordinator.data = data
        // An SVG image cannot execute script or load external resources.
        view.loadHTMLString("""
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; style-src 'unsafe-inline'">
        <style>html,body{margin:0;width:100%;height:100%}img{width:100%;height:100%;object-fit:contain}</style>
        <img src="data:image/svg+xml;base64,\(data.base64EncodedString())">
        """, baseURL: nil)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator { var data: Data? }
}

private struct ManifestAddonEditor: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store: AddonStore
    @State var addon: InstalledAddon
    @State private var link = ""
    @State private var checking = false
    @State private var message: String?
    private var installing: Bool { !addon.isBuiltIn && !store.installed.contains { $0.id == addon.id } }
    var body: some View {
        NavigationStack {
            Form {
                Section("Configuration") {
                    if !addon.isBuiltIn, !installing { TextField("Name", text: $addon.name) }
                    SecureField("Manifest URL", text: $link).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                        .accessibilityLabel(installing ? "Add-on manifest URL" : (addon.kind == .metadata ? "AIO Metadata manifest URL" : "Subtitle add-on manifest URL"))
                    Button {
                        checking = true; message = nil
                        Task {
                            defer { checking = false }
                            do {
                                let url = try SubtitleAddons.manifestURL(link)
                                if installing {
                                    let manifest = try await AddonMetadataClient.shared.manifest(url, refresh: true)
                                    try await store.install(manifest, at: url, draft: addon)
                                } else if addon.kind == .metadata {
                                    let manifest = try await AddonMetadataClient.shared.manifest(url, refresh: true)
                                    guard manifest.supportsAnimeMetadata else {
                                        throw APIError.message("This manifest does not provide compatible AniList metadata.")
                                    }
                                    try store.save(addon, manifest: link)
                                } else {
                                    try await SubtitleAddons(session: URLSession(configuration: .ephemeral)).validate(url)
                                    try store.save(addon, manifest: link)
                                }
                                dismiss()
                            } catch {
                                if let error = error as? APIError {
                                    message = error.localizedDescription
                                } else {
                                    message = "Could not verify this add-on. Check the configured manifest link and its connection."
                                }
                            }
                        }
                    } label: { if checking { ProgressView() } else { Text("Verify and save") } }.disabled(checking || link.isEmpty)
                    if let message { Text(message).font(.footnote).foregroundStyle(CloudTheme.cyan) }
                }
                if installing {
                    Section {
                        Text("Paste an install link for a metadata or subtitle add-on. Only one metadata add-on is active at a time.")
                            .font(.footnote).foregroundStyle(CloudTheme.muted)
                    }
                } else if addon.kind == .metadata {
                    Section {
                        Text("Paste your configured AIO Metadata manifest to use its posters, backgrounds and ratings with AnimeBox’s AniList catalog.")
                            .font(.footnote).foregroundStyle(CloudTheme.muted)
                    }
                }
                if addon.id == AddonConfiguration.subSenseID {
                    Section {
                        Link("Configure SubSense sources", destination: URL(string: "https://subsense.nepiraw.com/configure")!)
                        Text("The included configuration searches Arabic, English and Japanese and requests text-compatible captions. Optional SubSource, SubDL and Wyzie sources require your own keys in SubSense’s configuration page; paste its generated manifest here.")
                            .font(.footnote).foregroundStyle(CloudTheme.muted)
                    }
                }
                if addon.id == AddonConfiguration.openSubtitlesPlusID {
                    Section {
                        Text("The included configuration searches Arabic, English and Japanese. Movie-hash hints are sent by AnimeBox; additional provider-side retiming and AI-translated entries are off in this configuration. Paste another configured manifest to change those options.")
                            .font(.footnote).foregroundStyle(CloudTheme.muted)
                    }
                }
                if AddonConfiguration.defaultManifest(addon.id) != nil {
                    Section { Button("Restore included configuration") { store.restoreDefault(addon.id); dismiss() } }
                }
                if !addon.isBuiltIn, store.installed.contains(where: { $0.id == addon.id }) {
                    Section { Button("Remove add-on", role: .destructive) { store.remove(addon.id); dismiss() } }
                }
            }
            .scrollContentBackground(.hidden).background(CloudTheme.ink).tint(CloudTheme.cyan)
            .navigationTitle(addon.name).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onAppear { link = AddonConfiguration.manifest(for: addon)?.absoluteString ?? "" }
        }.preferredColorScheme(.dark)
    }
}
