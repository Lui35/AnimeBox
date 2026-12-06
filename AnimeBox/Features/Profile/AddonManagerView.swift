import SwiftUI
import UIKit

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
                            set: { store.setEnabled(addon.id, $0) }
                        ))
                        .labelsHidden()
                        .frame(minHeight: 44)
                        .accessibilityLabel("Enable \(addon.name)")
                    }
                    .padding(12)
                    .cloudPanel()
                }
                Button("Add subtitle add-on", systemImage: "plus.circle") {
                    editing = .init(id: UUID().uuidString, name: "Custom subtitles", kind: .subtitles, enabled: true, customManifest: true)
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
        .sheet(item: $editing) { addon in SubtitleAddonEditor(store: store, addon: addon) }
    }
    private func detail(for addon: InstalledAddon) -> String {
        if addon.kind == .playback {
            return SourceCredentials.load() == nil ? "Playback · Setup required" : "Playback"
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
        return ZStack {
            RoundedRectangle(cornerRadius: 12).fill(CloudTheme.ink)
            if let asset, let logo = UIImage(named: asset) {
                Image(uiImage: logo).resizable().scaledToFit().padding(5)
            } else {
                Image(systemName: addon.kind == .playback ? "play.rectangle.fill" : "captions.bubble.fill")
                    .foregroundStyle(CloudTheme.cyan)
            }
        }
        .frame(width: 52, height: 52)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityHidden(true)
    }

}

private struct SubtitleAddonEditor: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store: AddonStore
    @State var addon: InstalledAddon
    @State private var link = ""
    @State private var checking = false
    @State private var message: String?
    var body: some View {
        NavigationStack {
            Form {
                Section("Configuration") {
                    if !addon.isBuiltIn { TextField("Name", text: $addon.name) }
                    SecureField("Manifest URL", text: $link).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                        .accessibilityLabel("Subtitle add-on manifest URL")
                    Button {
                        checking = true; message = nil
                        Task {
                            defer { checking = false }
                            do {
                                let url = try SubtitleAddons.manifestURL(link)
                                try await SubtitleAddons(session: URLSession(configuration: .ephemeral)).validate(url)
                                try store.save(addon, manifest: link); dismiss()
                            } catch { message = "Could not verify this series subtitle add-on. Check its manifest link and connection." }
                        }
                    } label: { if checking { ProgressView() } else { Text("Verify and save") } }.disabled(checking || link.isEmpty)
                    if let message { Text(message).font(.footnote).foregroundStyle(CloudTheme.cyan) }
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
