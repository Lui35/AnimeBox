import SwiftUI

struct ProfileView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var pc = HomePCSettings.shared
    @AppStorage("playback.blurUnwatchedThumbnails") private var blurUnwatchedThumbnails = false
    @AppStorage("playback.skipFillerEpisodes") private var skipFillerEpisodes = true
    @State private var showingSources = false
    @AppStorage("playback.audioLanguage") private var audioLanguage = "ja"
    @AppStorage("playback.subtitleLanguage") private var subtitleLanguage = "ar"
    @AppStorage("playback.subtitleAddonEnabled") private var subtitleAddonEnabled = true
    @State private var showingAniList = false
    @State private var showingGemini = false
    @State private var showingHomePC = false
    @State private var sourceConnected = SourceCredentials.load() != nil

    var body: some View {
        NavigationStack {
            ZStack {
                CloudTheme.ink.ignoresSafeArea()
                Form {
                    Section {
                        HStack(spacing: 16) {
                            CloudLogo(size: 58)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(model.aniList.account?.name ?? "Your AnimeBox").font(.title3.bold())
                                Text(model.aniList.isConnected ? "Connected to AniList" : "A space for your next story").font(.subheadline).foregroundStyle(CloudTheme.muted)
                            }
                        }.padding(.vertical, 12)
                    }
                    Section {
                        settingsRow("AniList", subtitle: model.aniList.isConnected ? model.aniList.status : "Your lists, ratings and progress", icon: "person.crop.circle.fill", status: model.aniList.isConnected ? "Connected" : "Connect") { showingAniList = true }
                    } header: { Text("Accounts & connections") } footer: {
                        Text("Your private links and access tokens stay in this app’s Keychain.")
                    }
                    Section("Playback") {
                        Picker("Preferred audio", selection: $audioLanguage) {
                            Text("Japanese").tag("ja"); Text("English").tag("en"); Text("Arabic").tag("ar"); Text("Source default").tag("auto")
                        }
                        Picker("Preferred subtitles", selection: $subtitleLanguage) {
                            Text("Arabic").tag("ar"); Text("English").tag("en"); Text("Japanese").tag("ja"); Text("Off").tag("off")
                        }
                        settingsRow("PC enhancement", subtitle: pc.pairing == nil ? "Pair a PC for Anime4K A+A HQ" : pc.name + " · " + HomePCQuality.title(for: pc.resolution), icon: "desktopcomputer", status: pc.pairing == nil ? "Set up" : "Paired") { showingHomePC = true }
                        Toggle(isOn: $skipFillerEpisodes) {
                            rowLabel("Skip filler on tap", subtitle: "Hold Play Next to include fillers", icon: "forward.end.fill")
                        }
                        Toggle(isOn: $blurUnwatchedThumbnails) {
                            rowLabel("Hide unwatched thumbnails", subtitle: "Keep upcoming episodes spoiler-free", icon: "eye.slash.fill")
                        }
                    }
                    Section {
                        settingsRow("AIOStreams", subtitle: "Playback sources · TorBox", icon: "play.rectangle.fill", status: sourceConnected ? "Ready" : "Set up") { showingSources = true }
                        NavigationLink { SubtitleAddonSettingsView() } label: {
                            HStack {
                                rowLabel(SubtitleAddonCredentials.manifest == SubtitleAddons.defaultManifest ? "OpenSubtitles v3" : "Subtitle add-on", subtitle: "Subtitle results in the player", icon: "captions.bubble.fill")
                                Spacer(minLength: 8)
                                Text(subtitleAddonEnabled ? "Enabled" : "Off").font(.caption.weight(.medium)).foregroundStyle(CloudTheme.amber)
                            }
                        }
                    } header: { Text("Add-ons") } footer: {
                        Text("OpenSubtitles v3 is included by default. Browse and switch subtitle releases in the player. Private add-on links stay in Keychain.")
                    }
                    Section("Planning") {
                        settingsRow("Watch planner", subtitle: "Optional Gemini research and saved routes", icon: "list.number") { showingGemini = true }
                    }
                    Section {
                        NavigationLink { DownloadsView(downloads: model.downloads) } label: {
                            rowLabel("Downloads", subtitle: "Manage episodes and enhanced copies", icon: "arrow.down.circle.fill")
                        }
                        ClearAllResumePositionsRow(progress: model.playbackProgress).listRowInsets(EdgeInsets())
                    } header: { Text("On this device") } footer: {
                        Text("Clearing resume positions keeps your watched history and AniList list entries.")
                    }
                    Section("About") {
                        LabeledContent { Text(version).foregroundStyle(CloudTheme.muted) } label: { rowLabel("AnimeBox", subtitle: "Native anime discovery and playback", icon: "app.fill") }
                        NavigationLink("Open-source licenses") { OpenSourceLicensesView() }
                        Link(destination: URL(string: "https://github.com/Lui35/AnimeBox")!) {
                            rowLabel("Project & releases", subtitle: "Updates, source and setup guides", icon: "arrow.up.right.square")
                        }.foregroundStyle(.white)
                    }
                    if model.aniList.isConnected {
                        Section { Button("Disconnect AniList", role: .destructive) { model.disconnectAniList() } } footer: {
                            Text("Your downloads, plans and local collection stay on this device.")
                        }
                    }
                }
                .scrollContentBackground(.hidden).tint(CloudTheme.amber)
                .frame(maxWidth: 760).frame(maxWidth: .infinity)
            }
            .navigationTitle("Settings")
            .sheet(isPresented: $showingSources, onDismiss: { sourceConnected = SourceCredentials.load() != nil }) { PlaybackSourceSetupView() }
            .sheet(isPresented: $showingAniList) { AniListSetupView(sync: model.aniList) }
            .sheet(isPresented: $showingGemini) { GeminiSetupView(settings: model.gemini) }
            .sheet(isPresented: $showingHomePC) { HomePCSetupView() }
        }
    }
    private var version: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.2.0")
            + " (" + (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1") + ")"
    }
    private func rowLabel(_ title: String, subtitle: String, icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.subheadline.weight(.semibold)).foregroundStyle(CloudTheme.amber)
                .frame(width: 32, height: 32).background(CloudTheme.amber.opacity(0.12), in: RoundedRectangle(cornerRadius: 8)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                Text(subtitle).font(.caption).foregroundStyle(CloudTheme.muted).fixedSize(horizontal: false, vertical: true)
            }
        }.padding(.vertical, 5)
    }
    private func settingsRow(_ title: String, subtitle: String, icon: String, status: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                rowLabel(title, subtitle: subtitle, icon: icon)
                Spacer(minLength: 8)
                if let status { Text(status).font(.caption.weight(.medium)).foregroundStyle(CloudTheme.amber).lineLimit(1) }
                Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(CloudTheme.muted).accessibilityHidden(true)
            }.frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

private struct ClearAllResumePositionsRow: View {
    @ObservedObject var progress: PlaybackProgressStore
    @State private var confirmingClear = false

    var body: some View {
        Button {
            confirmingClear = true
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "clock.arrow.circlepath").frame(width: 24)
                Text("Clear All Resume Positions")
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(CloudTheme.muted)
            }
            .padding(16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(progress.entries.isEmpty)
        .opacity(progress.entries.isEmpty ? 0.5 : 1)
        .confirmationDialog("Clear all resume positions?", isPresented: $confirmingClear, titleVisibility: .visible) {
            Button("Clear All Resume Positions", role: .destructive) {
                progress.clearAll()
            }
        } message: {
            Text("Episodes with a saved position will start from the beginning. Watched checkmarks are kept.")
        }
    }
}

private struct AniListSetupView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var sync: AniListSyncManager
    @State private var isConnecting = false

    var body: some View {
        NavigationStack {
            ZStack {
                CloudBackground()
                ScrollView {
                    VStack(spacing: 18) {
                        Image(systemName: "link.circle.fill")
                            .font(.system(size: 58)).foregroundStyle(CloudTheme.cyan)
                        Text(sync.account.map { "Connected as \($0.name)" } ?? "Connect AniList")
                            .font(.title2.bold())
                        Text("Anime statuses and the highest watched episode can stay in sync. AnimeBox keeps your detailed episode history locally.")
                            .font(.subheadline).foregroundStyle(CloudTheme.muted).multilineTextAlignment(.center)

                        if sync.isConnected { connectedControls }
                        else { setupControls }

                        VStack(alignment: .leading, spacing: 8) {
                            Label("Safe synchronization", systemImage: "shield.checkered")
                                .font(.headline).foregroundStyle(CloudTheme.cyan)
                            Text("Every sync downloads AniList first. The first connection imports your collection without uploading. Entries use their exact AniList IDs.")
                                .font(.caption).foregroundStyle(CloudTheme.muted)
                            Text("All six statuses, favorites, ratings, notes, rewatches and custom lists synchronize. Your detailed episode history and downloads stay local.")
                                .font(.caption).foregroundStyle(CloudTheme.muted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).padding(16).cloudPanel()
                    }
                    .padding(24)
                }
            }
            .navigationTitle("AniList")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
        }
    }

    private var setupControls: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("One-time setup").font(.headline)
            Text("Create an AniList developer client and set its redirect URL to:")
                .font(.caption).foregroundStyle(CloudTheme.muted)
            Text(sync.callbackURL)
                .font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                .foregroundStyle(CloudTheme.cyan)
            Link("Open AniList developer settings", destination: URL(string: "https://anilist.co/settings/developer")!)
                .font(.subheadline.weight(.semibold))
            TextField("Numeric client ID", text: $sync.clientID)
                .keyboardType(.numberPad).textContentType(.none)
                .padding(14).background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
            Button {
                Task {
                    isConnecting = true
                    _ = await model.connectAniList()
                    isConnecting = false
                }
            } label: {
                Group {
                    if isConnecting { ProgressView() }
                    else { Label("Authorize with AniList", systemImage: "person.badge.key.fill") }
                }
                .frame(maxWidth: .infinity).frame(height: 48)
            }
            .buttonStyle(.borderedProminent).tint(CloudTheme.violet)
            .disabled(Int(sync.clientID.trimmingCharacters(in: .whitespacesAndNewlines)) == nil || isConnecting)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(18).cloudPanel()
    }

    private var connectedControls: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Automatic sync").font(.headline)
                    Text(sync.status).font(.caption).foregroundStyle(CloudTheme.muted)
                }
                Spacer()
                if sync.isSyncing { ProgressView() }
                else { Image(systemName: "checkmark.seal.fill").foregroundStyle(CloudTheme.cyan) }
            }.padding(16)
            Divider().overlay(Color.white.opacity(0.08))
            Button { Task { await model.syncAniListNow() } } label: {
                Label("Sync AniList now", systemImage: "arrow.triangle.2.circlepath").frame(maxWidth: .infinity).padding(16)
            }.buttonStyle(.plain).disabled(sync.isSyncing)
            Divider().overlay(Color.white.opacity(0.08))
            Button(role: .destructive) { model.disconnectAniList() } label: {
                Label("Disconnect AniList", systemImage: "link.badge.minus").frame(maxWidth: .infinity).padding(16)
            }.buttonStyle(.plain)
        }.cloudPanel()
    }
}

private struct OpenSourceLicensesView: View {
    var body: some View {
        ScrollView {
            Text((Bundle.main.url(forResource: "ThirdPartyLicenses", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) }) ?? "See the AnimeBox repository for source and licenses.")
                .font(.footnote).textSelection(.enabled).frame(maxWidth: 760, alignment: .leading).padding()
        }.navigationTitle("Open-source licenses").navigationBarTitleDisplayMode(.inline)
    }
}

private struct SubtitleAddonSettingsView: View {
    @AppStorage("playback.subtitleAddonEnabled") private var enabled = true
    @State private var manifest = SubtitleAddonCredentials.load() ?? SubtitleAddons.defaultManifest.absoluteString
    @State private var saving = false
    @State private var status: String?
    var body: some View {
        Form {
            Section {
                Toggle("Enable subtitle add-on", isOn: $enabled)
            } footer: {
                Text("When enabled, missing preferred subtitles are searched automatically. Open the player’s Subtitles panel to browse all languages, compare releases and switch results. Embedded and saved tracks remain available when the add-on is off.")
            }
            Section {
                SecureField("Subtitle addon manifest URL", text: $manifest).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                Button {
                    saving = true; status = nil
                    Task {
                        defer { saving = false }
                        do {
                            let url = try SubtitleAddons.manifestURL(manifest)
                            try await SubtitleAddons(session: URLSession(configuration: .ephemeral)).validate(url)
                            try SubtitleAddonCredentials.save(manifest)
                            status = "Subtitle addon saved."
                        } catch { status = "Could not verify this subtitle addon. Check the manifest URL and try again." }
                    }
                } label: { if saving { ProgressView() } else { Text("Verify and save") } }.disabled(saving)
                Button("Use official OpenSubtitles") {
                    SubtitleAddonCredentials.reset(); manifest = SubtitleAddons.defaultManifest.absoluteString; status = "Using official OpenSubtitles."
                }
                if let status { Text(status).font(.footnote).foregroundStyle(CloudTheme.muted) }
            } header: { Text("Provider") } footer: {
                Text("The official OpenSubtitles v3 addon works without adding an API key here. Other compatible subtitle addon manifests can be pasted above and are stored in Keychain. Only episode identity and file matching hints are sent; video links and playback credentials are not shared. Subtitle availability and timing vary by release.")
            }
        }.navigationTitle("Subtitle add-on").navigationBarTitleDisplayMode(.inline).tint(CloudTheme.amber)
    }
}
