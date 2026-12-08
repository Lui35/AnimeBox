import SwiftUI

struct ProfileView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var addons = AddonStore.shared
    @State private var showingAniList = false
    @State private var showingGemini = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        AddonManagerView(store: addons)
                    } label: {
                        SettingsDestination("Add-ons", icon: "puzzlepiece.extension", detail: "\(addons.installed.filter(\.enabled).count) enabled")
                    }
                    NavigationLink {
                        PlaybackSettingsView()
                    } label: {
                        SettingsDestination("Playback", icon: "play.rectangle", detail: "Languages and controls")
                    }
                }
                Section("Account & planning") {
                    Button { showingAniList = true } label: {
                        SettingsDestination("AniList", icon: "person.crop.circle",
                                            detail: model.aniList.account?.name ?? "Connect", showsChevron: true)
                    }.buttonStyle(.plain)
                    Button { showingGemini = true } label: {
                        SettingsDestination("Watch planner", icon: "list.number", showsChevron: true)
                    }.buttonStyle(.plain)
                }
                Section("On this device") {
                    NavigationLink {
                        DownloadsView(downloads: model.downloads)
                    } label: {
                        SettingsDestination("Downloads", icon: "arrow.down.circle")
                    }
                    NavigationLink {
                        DeviceSettingsView(progress: model.playbackProgress)
                    } label: {
                        SettingsDestination("Device", icon: "iphone", detail: "Thumbnails and resume")
                    }
                    NavigationLink {
                        AboutSettingsView()
                    } label: {
                        SettingsDestination("About", icon: "info.circle")
                    }
                }
            }
            .settingsForm()
            .navigationTitle("Settings")
            .sheet(isPresented: $showingAniList) { AniListSetupView(sync: model.aniList) }
            .sheet(isPresented: $showingGemini) { GeminiSetupView(settings: model.gemini) }
        }
    }
}

private struct SettingsDestination: View {
    let title: String
    let icon: String
    var detail: String?
    var showsChevron = false

    init(_ title: String, icon: String, detail: String? = nil, showsChevron: Bool = false) {
        self.title = title
        self.icon = icon
        self.detail = detail
        self.showsChevron = showsChevron
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.body.weight(.medium))
                .foregroundStyle(CloudTheme.cyan)
                .frame(width: 25)
                .accessibilityHidden(true)
            Text(title).font(.body.weight(.medium))
            Spacer(minLength: 8)
            if let detail {
                Text(detail).font(.caption).foregroundStyle(CloudTheme.muted)
                    .multilineTextAlignment(.trailing)
            }
            if showsChevron {
                Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
                    .foregroundStyle(CloudTheme.muted).accessibilityHidden(true)
            }
        }
        .foregroundStyle(.white)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}

private struct PlaybackSettingsView: View {
    @AppStorage("playback.audioLanguage") private var audioLanguage = "ja"
    @AppStorage("playback.subtitleLanguage") private var subtitleLanguage = "ar"
    @AppStorage("playback.subtitleBackgroundOpacity") private var subtitleBackgroundOpacity = 0.0
    @AppStorage("playback.skipFillerEpisodes") private var skipFillerEpisodes = true
    @AppStorage("playback.introSkip.enabled") private var introSkipEnabled = true
    @AppStorage("playback.introDB.endpoint") private var introDBEndpoint = IntroDBClient.defaultEndpoint
    @AppStorage("playback.fullscreen.showToolsOnTap") private var showToolsOnTap = false
    @AppStorage("playback.fullscreen.controlsTimeout") private var controlsTimeout = 3
    @AppStorage("playback.seekInterval") private var seekInterval = 15
    @ObservedObject private var pc = HomePCSettings.shared
    @State private var showingHomePC = false

    var body: some View {
        Form {
            Section("Languages") {
                Picker("Preferred audio", selection: $audioLanguage) {
                    Text("Japanese").tag("ja"); Text("English").tag("en"); Text("Arabic").tag("ar"); Text("Source default").tag("auto")
                }
                Picker("Preferred subtitles", selection: $subtitleLanguage) {
                    Text("Arabic").tag("ar"); Text("English").tag("en"); Text("Japanese").tag("ja"); Text("Off").tag("off")
                }
            }
            Section("Controls") {
                Picker("Fullscreen tools", selection: $showToolsOnTap) {
                    Text("On swipe up").tag(false)
                    Text("On tap").tag(true)
                }
                Picker("Hide fullscreen controls", selection: $controlsTimeout) {
                    Text("After 3 seconds").tag(3)
                    Text("After 5 seconds").tag(5)
                    Text("Manually").tag(0)
                }
                Picker("Skip interval", selection: $seekInterval) {
                    Text("10 seconds").tag(10)
                    Text("15 seconds").tag(15)
                    Text("30 seconds").tag(30)
                }
            }
            Section("Subtitle appearance") {
                SubtitleBackgroundSlider(opacity: $subtitleBackgroundOpacity)
            }
            Section("Episodes") {
                Toggle("Show recap, intro and credits buttons", isOn: $introSkipEnabled)
                TextField("IntroDB endpoint", text: $introDBEndpoint)
                    .textContentType(.URL).keyboardType(.URL)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Reset IntroDB endpoint") { introDBEndpoint = IntroDBClient.defaultEndpoint }
                    .disabled(introDBEndpoint == IntroDBClient.defaultEndpoint)
                Toggle("Skip filler on tap", isOn: $skipFillerEpisodes)
            }
            Section {
                Button { showingHomePC = true } label: {
                    SettingsDestination("PC enhancement", icon: "desktopcomputer",
                                        detail: pc.pairing == nil ? "Set up" : pc.name, showsChevron: true)
                }.buttonStyle(.plain)
            }
        }
        .settingsForm()
        .navigationTitle("Playback")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingHomePC) { HomePCSetupView() }
    }
}

private struct DeviceSettingsView: View {
    @AppStorage("playback.blurUnwatchedThumbnails") private var blurUnwatchedThumbnails = false
    @ObservedObject var progress: PlaybackProgressStore

    var body: some View {
        Form {
            Section {
                Toggle("Hide unwatched thumbnails", isOn: $blurUnwatchedThumbnails)
            }
            Section {
                ClearAllResumePositionsRow(progress: progress).listRowInsets(EdgeInsets())
            } footer: {
                Text("Clearing resume positions keeps your watched history.")
            }
        }
        .settingsForm()
        .navigationTitle("Device")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct AboutSettingsView: View {
    private var version: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
        return "\(version) (\(build))"
    }

    var body: some View {
        Form {
            Section {
                LabeledContent("Version", value: version)
                NavigationLink("Open-source licenses") { OpenSourceLicensesView() }
                Link("Project & releases", destination: URL(string: "https://github.com/Lui35/AnimeBox")!)
            }
        }
        .settingsForm()
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private extension View {
    func settingsForm() -> some View {
        scrollContentBackground(.hidden)
            .tint(CloudTheme.cyan)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
            .background { CloudTheme.ink.ignoresSafeArea() }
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
