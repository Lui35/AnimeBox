import AVFoundation
import SwiftUI

enum PlaybackPanelTab: String, CaseIterable, Identifiable {
    case subtitles = "Subtitles", audio = "Audio", sources = "Sources", playback = "Video"
    var id: Self { self }
    var icon: String { switch self { case .subtitles: "captions.bubble"; case .audio: "waveform"; case .sources: "rectangle.stack"; case .playback: "slider.horizontal.3" } }
}

struct PlaybackPanelLauncher<Panel: View>: View {
    @ViewBuilder let panel: (PlaybackPanelTab) -> Panel
    var onInteraction: (Bool) -> Void = { _ in }
    @State private var selected: PlaybackPanelTab?
    var body: some View {
        HStack(spacing: 8) {
            ForEach(PlaybackPanelTab.allCases) { tab in
                Button { onInteraction(true); selected = tab } label: {
                    VStack(spacing: 4) {
                        Image(systemName: tab.icon).font(.body.weight(.semibold))
                        Text(tab.rawValue).font(.caption2.weight(.semibold))
                    }.frame(maxWidth: .infinity, minHeight: 48)
                }.accessibilityLabel("Open \(tab.rawValue.lowercased()) panel")
            }
        }
        .buttonStyle(.plain).foregroundStyle(.white)
        .padding(6).background(CloudTheme.ink.opacity(0.9), in: RoundedRectangle(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).stroke(.white.opacity(0.12)) }
        .sheet(item: $selected, onDismiss: { onInteraction(false) }) { tab in
            panel(tab).presentationDetents([.large]).presentationDragIndicator(.visible)
        }
    }
}

/// AnimeBox-owned controls over the existing playback engine, shared by inline and fullscreen.
struct PlaybackPanel: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var tracks: PlaybackTracks
    let player: AVPlayer
    let title: String
    let releaseName: String
    let sources: [StreamCandidate]
    let selectedSourceID: String?
    let selectSource: (StreamCandidate) -> Void
    let findSubtitles: () -> Void
    var pcAudio: [HomePCTrack] = []
    var pcSubtitles: [HomePCTrack] = []
    var selectedPCAudio = -1
    var selectPCAudio: ((HomePCTrack) -> Void)?
    var selectPCSubtitle: ((HomePCTrack) -> Void)?
    var isEnhanced = false
    var selectEnhancement: ((Anime4KPlaybackMode) -> Void)?
    var playOnPC: (() -> Void)?
    var useOriginal: (() -> Void)?
    @AppStorage("playback.anime4k.mode") private var anime4KMode = "off"
    @State var tab: PlaybackPanelTab
    @State private var subtitleFilter = ""
    @State private var showSubtitleAdjustments = false
    @State private var languageFilter = "all"
    @State private var syncFrame: SyncFrame?
    @State private var speed: Float = 1
    @State private var shouldResumeAfterSync = false
    @AppStorage("playback.videoFit") private var videoFit = "fit"
    @AppStorage("playback.subtitleSize") private var subtitleSize = 20.0
    @AppStorage("playback.subtitleBottom") private var subtitleBottom = 70.0
    @AppStorage("playback.subtitleAddonEnabled") private var addonEnabled = true
    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("NOW PLAYING").font(.caption.weight(.bold)).tracking(2).foregroundStyle(CloudTheme.amber)
                    Text(title).font(.title3.bold())
                    Text(releaseName).font(.caption).foregroundStyle(CloudTheme.muted).lineLimit(2)
                }
                Spacer(minLength: 8)
                Button { dismiss() } label: { Image(systemName: "xmark").frame(width: 44, height: 44).background(.white.opacity(0.08), in: Circle()) }
                    .accessibilityLabel("Close playback panel")
            }.padding(20)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(PlaybackPanelTab.allCases) { value in
                        Button { tab = value } label: {
                            Label(value.rawValue, systemImage: value.icon).font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 16).frame(minHeight: 44)
                                .background(tab == value ? CloudTheme.amber : .white.opacity(0.07), in: Capsule())
                                .foregroundStyle(tab == value ? CloudTheme.ink : .white)
                        }.accessibilityAddTraits(tab == value ? [.isSelected] : []).id(value)
                    }
                }.padding(.horizontal, 20)
                }
                .onAppear { proxy.scrollTo(tab, anchor: .center) }
                .onChange(of: tab) { _, value in proxy.scrollTo(value, anchor: .center) }
            }.padding(.bottom, 16)
            Divider().overlay(.white.opacity(0.08))
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    switch tab {
                    case .subtitles: subtitleContent
                    case .audio: audioContent
                    case .sources: sourceContent
                    case .playback: videoContent
                    }
                }.padding(20)
            }
        }
        .foregroundStyle(.white).background(CloudTheme.ink).tint(CloudTheme.amber).buttonStyle(.plain)
        .preferredColorScheme(.dark)
        .onAppear { speed = player.defaultRate }
        .task(id: tab) {
            if tab == .subtitles, !tracks.hasAllOnlineResults, addonEnabled, !tracks.isFindingSubtitles { findSubtitles() }
        }
        .sheet(item: $syncFrame, onDismiss: {
            if shouldResumeAfterSync, player.currentItem != nil { player.play() }
            shouldResumeAfterSync = false
        }) { frame in
            SubtitleLineSyncView(tracks: tracks, frame: frame)
        }
    }

    @ViewBuilder private var subtitleContent: some View {
        choice("Off", detail: "Disable captions", selected: tracks.selectedSubtitle == "off") { tracks.off() }
        Text("Active · " + tracks.selectedSubtitleName).font(.caption).foregroundStyle(CloudTheme.muted)
        Button { showSubtitleAdjustments.toggle() } label: {
            HStack {
                Label("Sync & appearance", systemImage: "slider.horizontal.3")
                Spacer()
                Image(systemName: showSubtitleAdjustments ? "chevron.up" : "chevron.down")
            }.font(.headline).frame(minHeight: 44).contentShape(Rectangle())
        }.accessibilityLabel("Sync & appearance").accessibilityValue(showSubtitleAdjustments ? "Expanded" : "Collapsed")
        if showSubtitleAdjustments {
            VStack(alignment: .leading, spacing: 20) { subtitleAdjustments }.frame(maxWidth: .infinity, alignment: .leading)
        }
        if !tracks.embedded.isEmpty {
            heading("In this video", detail: "Embedded tracks use this release’s timeline.")
            ForEach(Array(tracks.embedded.enumerated()), id: \.offset) { _, value in
                choice(value.displayName, detail: "Embedded", selected: tracks.selectedSubtitle == "embedded:" + value.displayName) { tracks.selectEmbedded(value) }
            }
        }
        if !pcSubtitles.isEmpty {
            heading("From Home PC", detail: "Text tracks extracted from the selected video.")
            ForEach(pcSubtitles) { value in
                choice(value.name, detail: "PC text track", selected: tracks.selectedSubtitle == "pc:\(value.index)") { selectPCSubtitle?(value) }
            }
        }
        heading("Online results · \(tracks.external.count)", detail: "Choose a different subtitle release if its edit does not match. Matching hints do not guarantee synchronization.")
        if !tracks.external.isEmpty {
            Picker("Language", selection: $languageFilter) {
                Text("All languages").tag("all")
                ForEach(Array(Set(tracks.external.map { TrackLanguage.normalized($0.lang) ?? $0.lang })).sorted(), id: \.self) { language in Text(TrackLanguage.name(language)).tag(language) }
            }.pickerStyle(.menu).frame(minHeight: 44)
        }
        HStack {
            TextField("Filter subtitle results", text: $subtitleFilter).textInputAutocapitalization(.never).autocorrectionDisabled()
                .accessibilityLabel("Filter subtitle results")
            if tracks.isFindingSubtitles { ProgressView() }
                Button(action: findSubtitles) { Image(systemName: "arrow.clockwise").frame(width: 44, height: 44) }
                .disabled(tracks.isFindingSubtitles || !addonEnabled).accessibilityLabel("Find online subtitles")
        }.padding(.leading, 14).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
        if !addonEnabled { Text("Enable OpenSubtitles in Settings → Add-ons to search online.").font(.footnote).foregroundStyle(CloudTheme.muted) }
        ForEach(tracks.external.filter { matchesFilter($0.name ?? "", language: $0.lang) }) { value in
            choice(TrackLanguage.name(value.lang) + " · " + (value.name ?? "Subtitle \(resultNumber(value.id))"),
                   detail: value.match?.label ?? "Provided by playback source", selected: tracks.selectedSubtitle == value.id) { tracks.selectExternal(value) }
        }
        ForEach(tracks.cached.filter { value in !tracks.external.contains { $0.id == value.id } && matchesFilter(value.name ?? "", language: value.language) }) { value in
            choice(TrackLanguage.name(value.language) + " · " + (value.name ?? "Saved subtitle"), detail: "Saved on this phone · " + (value.match?.label ?? "Text track"), selected: tracks.selectedSubtitle == value.id) { tracks.selectCached(value) }
        }
        if tracks.external.isEmpty && tracks.cached.isEmpty && !tracks.isFindingSubtitles { Text("Search to see the available results for this episode.").font(.footnote).foregroundStyle(CloudTheme.muted) }
        if let status = tracks.subtitleStatus { Text(status).font(.footnote).foregroundStyle(CloudTheme.muted) }
        if tracks.isLoadingSubtitle { ProgressView("Loading selected subtitles…") }
        if let error = tracks.error { Text(error).font(.footnote).foregroundStyle(CloudTheme.amber) }
    }
    @ViewBuilder private var subtitleAdjustments: some View {
        if tracks.canAdjustTiming {
            heading("Subtitle sync", detail: tracks.selectedSubtitleName)
            VStack(spacing: 14) {
                HStack {
                    Button { tracks.adjustTiming(by: -0.25) } label: { Label("Earlier", systemImage: "minus").frame(maxWidth: .infinity, minHeight: 44) }
                    Text(String(format: "%+.2f s", tracks.timing.offset)).font(.headline.monospacedDigit()).accessibilityIdentifier("subtitle-delay")
                    Button { tracks.adjustTiming(by: 0.25) } label: { Label("Later", systemImage: "plus").frame(maxWidth: .infinity, minHeight: 44) }
                }
                Text("Earlier if text appears late. Later if text appears before the dialogue.").font(.caption).foregroundStyle(CloudTheme.muted)
                HStack {
                    Button("Sync to dialogue") { captureFrame(drift: false) }.frame(minHeight: 44)
                    Spacer()
                    Button("Reset") { tracks.resetTiming() }.frame(minHeight: 44)
                }
                if tracks.syncAnchor != nil {
                    Button("Correct drift with a later line") { captureFrame(drift: true) }.frame(minHeight: 44)
                    Text("Play at least a minute further, pause at dialogue and choose its line. Different scene cuts need another subtitle release.").font(.caption).foregroundStyle(CloudTheme.muted)
                }
                if abs(tracks.timing.rate - 1) > 0.00001 { Text(String(format: "Timing rate %.4f×", tracks.timing.rate)).font(.caption.monospacedDigit()) }
            }.padding(16).background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 18))
        }
        heading("Appearance", detail: "Shared by normal, Anime4K and PC playback.")
        VStack(alignment: .leading, spacing: 12) {
            Text("Text size · \(Int(subtitleSize))")
            Slider(value: $subtitleSize, in: 16...36, step: 1).accessibilityLabel("Subtitle text size")
            Text("Bottom spacing · \(Int(subtitleBottom))")
            Slider(value: $subtitleBottom, in: 20...160, step: 5).accessibilityLabel("Subtitle bottom spacing")
        }.padding(16).background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 18))
    }
    @ViewBuilder private var audioContent: some View {
        heading("Audio tracks", detail: "Japanese is preferred when available. Your selection stays in control.")
        if let selectPCAudio {
            ForEach(pcAudio) { value in choice(value.name, detail: "Home PC", selected: selectedPCAudio == value.index) { selectPCAudio(value); dismiss() } }
        } else {
            ForEach(Array(tracks.audio.enumerated()), id: \.offset) { _, value in
                choice(value.displayName, detail: "In this video", selected: tracks.selectedAudio == value.displayName) { tracks.selectAudio(value) }
            }
        }
        if tracks.audio.isEmpty && pcAudio.isEmpty { Text("No alternate audio tracks are available.").foregroundStyle(CloudTheme.muted) }
        if let notice = tracks.audioNotice { Text(notice).font(.footnote).foregroundStyle(CloudTheme.amber) }
    }
    @ViewBuilder private var sourceContent: some View {
        heading("Playback sources", detail: "Changing release reloads the video. Each release has its own subtitle timing.")
        if sources.isEmpty { Text("Playing a saved copy on this phone.").foregroundStyle(CloudTheme.muted) }
        ForEach(Array(sources.enumerated()), id: \.element.id) { index, value in
            choice(value.title.isEmpty ? "Source \(index + 1)" : value.title,
                   detail: value.filename ?? "Direct video", selected: value.id == selectedSourceID) { dismiss(); selectSource(value) }
        }
    }
    @ViewBuilder private var videoContent: some View {
        heading("Playback speed", detail: "Audio, video and subtitles follow the same playback clock.")
        LazyVGrid(columns: [.init(.adaptive(minimum: 80))], spacing: 8) {
            ForEach([Float(0.75), 1, 1.25, 1.5, 2], id: \.self) { value in
                Button { speed = value; player.defaultRate = value; if player.rate != 0 { player.rate = value } } label: {
                    Text(String(format: "%g×", value)).font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                        .background(speed == value ? CloudTheme.amber : .white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
                        .foregroundStyle(speed == value ? CloudTheme.ink : .white)
                }.accessibilityAddTraits(speed == value ? [.isSelected] : [])
            }
        }
        heading("Picture size", detail: "Fit shows the whole frame. Fill crops the edges to fill the screen.")
        choice("Fit", detail: "Original aspect ratio", selected: videoFit == "fit") { videoFit = "fit" }
        choice("Fill", detail: "Crop to screen", selected: videoFit == "fill") { videoFit = "fill" }
        heading("Enhancement", detail: isEnhanced ? "Playing an enhanced copy. Phone processing is off." : "Phone Anime4K uses the same audio and subtitle controls.")
        if !isEnhanced, let selectEnhancement {
            Picker("Phone Anime4K", selection: Binding(get: { anime4KMode }, set: { value in
                if let mode = Anime4KPlaybackMode(rawValue: value) { selectEnhancement(mode) }
            })) {
                ForEach(Anime4KPlaybackMode.allCases) { mode in Text(mode.fullDisplayName).tag(mode.rawValue) }
            }.pickerStyle(.menu).frame(minHeight: 44)
        }
        if let playOnPC { Button("Enhance on Home PC") { dismiss(); playOnPC() }.frame(minHeight: 44) }
        if isEnhanced, let useOriginal { Button("Use original video") { dismiss(); useOriginal() }.frame(minHeight: 44) }
    }
    private func heading(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) { Text(title).font(.headline); Text(detail).font(.footnote).foregroundStyle(CloudTheme.muted) }
    }
    private func choice(_ title: String, detail: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) { Text(title).font(.subheadline.weight(.semibold)); Text(detail).font(.caption).foregroundStyle(CloudTheme.muted) }
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle").foregroundStyle(selected ? CloudTheme.amber : CloudTheme.muted)
            }.padding(16).frame(maxWidth: .infinity, minHeight: 56)
                .background(selected ? CloudTheme.amber.opacity(0.12) : .white.opacity(0.05), in: RoundedRectangle(cornerRadius: 16))
                .overlay { RoundedRectangle(cornerRadius: 16).stroke(selected ? CloudTheme.amber.opacity(0.6) : .white.opacity(0.08)) }
                .contentShape(RoundedRectangle(cornerRadius: 16))
        }.accessibilityAddTraits(selected ? [.isSelected] : [])
    }
    private func resultNumber(_ id: String) -> Int { (tracks.external.firstIndex { $0.id == id } ?? 0) + 1 }
    private func matchesFilter(_ name: String, language: String) -> Bool {
        (languageFilter == "all" || (TrackLanguage.normalized(language) ?? language) == languageFilter) &&
            (subtitleFilter.isEmpty || (name + " " + TrackLanguage.name(language)).localizedCaseInsensitiveContains(subtitleFilter))
    }
    private func captureFrame(drift: Bool) {
        let position = player.currentTime().seconds
        guard position.isFinite else { return }
        shouldResumeAfterSync = player.rate != 0
        player.pause()
        syncFrame = SyncFrame(time: position, drift: drift)
    }
}

struct SyncFrame: Identifiable { let id = UUID(); var time: Double; var drift: Bool }
private struct SubtitleLineSyncView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var tracks: PlaybackTracks
    let frame: SyncFrame
    @State private var query = ""
    private var lines: [SubtitleCue] {
        let rows = tracks.subtitleCues.filter { query.isEmpty || $0.text.localizedCaseInsensitiveContains(query) }
        return Array(rows.sorted { abs($0.start - tracks.timing.subtitleTime(at: frame.time)) < abs($1.start - tracks.timing.subtitleTime(at: frame.time)) }.prefix(80))
    }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Video paused at \(PlaybackTimeFormatter.string(frame.time)). Select the line spoken at this moment.")
                    TextField("Search subtitle text", text: $query).accessibilityLabel("Search subtitle text")
                    if let error = tracks.error { Text(error).foregroundStyle(CloudTheme.amber) }
                }
                Section("Nearest lines · search to find others") {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, cue in
                        Button {
                            if tracks.align(cue: cue, at: frame.time, correctDrift: frame.drift) { dismiss() }
                        } label: {
                            VStack(alignment: .leading, spacing: 6) { Text(cue.text).foregroundStyle(.white); Text(PlaybackTimeFormatter.string(cue.start)).font(.caption.monospacedDigit()).foregroundStyle(CloudTheme.muted) }.padding(.vertical, 8)
                        }
                    }
                }
            }.scrollContentBackground(.hidden).background(CloudTheme.ink)
                .navigationTitle(frame.drift ? "Correct drift" : "Sync to dialogue").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }.preferredColorScheme(.dark).tint(CloudTheme.amber)
    }
}
