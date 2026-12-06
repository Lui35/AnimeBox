import SwiftUI

struct AddonManagerView: View {
    @ObservedObject var store: AddonStore
    @State private var showingAIO = false
    @State private var editing: InstalledAddon?
    var body: some View {
        Form {
            Section {
                Text("Enable the sources you want AnimeBox to use. Subtitle searches combine the enabled providers and show where each result came from.")
                    .font(.subheadline).foregroundStyle(CloudTheme.muted)
            }
            Section("Installed") {
                ForEach(store.installed) { addon in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 12) {
                            Image(systemName: addon.kind == .playback ? "play.rectangle.fill" : "captions.bubble.fill")
                                .foregroundStyle(CloudTheme.amber).frame(width: 32)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(addon.name).font(.headline)
                                Text(addon.kind == .playback ? "Playback · \(SourceCredentials.load() == nil ? "Not connected" : "Connected")" : "Subtitles · \(addon.customManifest ? "Configured" : "Included")")
                                    .font(.caption).foregroundStyle(CloudTheme.muted)
                            }
                            Spacer()
                            Toggle(addon.name, isOn: Binding(get: { addon.enabled }, set: { store.setEnabled(addon.id, $0) })).labelsHidden()
                                .accessibilityLabel("Enable \(addon.name)")
                        }
                        Button {
                            if addon.kind == .playback { showingAIO = true } else { editing = addon }
                        } label: {
                            HStack { Text("Configure \(addon.name)"); Spacer(); Image(systemName: "chevron.right") }.font(.subheadline).frame(minHeight: 44)
                        }
                    }.padding(.vertical, 8)
                }
            }
            Section {
                Button("Add subtitle add-on", systemImage: "plus.circle") {
                    editing = .init(id: UUID().uuidString, name: "Custom subtitles", kind: .subtitles, enabled: true, customManifest: true)
                }.frame(minHeight: 44)
            } footer: {
                Text("Configured links stay in this app’s Keychain. Disabling an add-on stops new lookups; saved captions and current playback remain available. Subtitle availability and timing depend on the provider and release.")
            }
        }
        .scrollContentBackground(.hidden).background(CloudTheme.ink).tint(CloudTheme.amber)
        .navigationTitle("Add-ons").navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingAIO) { PlaybackSourceSetupView() }
        .sheet(item: $editing) { addon in SubtitleAddonEditor(store: store, addon: addon) }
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
                    if let message { Text(message).font(.footnote).foregroundStyle(CloudTheme.amber) }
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
            .scrollContentBackground(.hidden).background(CloudTheme.ink).tint(CloudTheme.amber)
            .navigationTitle(addon.name).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onAppear { link = AddonConfiguration.manifest(for: addon)?.absoluteString ?? "" }
        }.preferredColorScheme(.dark)
    }
}
