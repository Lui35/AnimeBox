import SwiftUI

enum PlaybackPanelTab: String, CaseIterable, Identifiable {
    case subtitles = "Subtitles", audio = "Audio", sources = "Sources", playback = "Video", info = "Info"
    var id: Self { self }
    var icon: String { switch self { case .subtitles: "captions.bubble"; case .audio: "waveform"; case .sources: "rectangle.stack"; case .playback: "slider.horizontal.3"; case .info: "info.circle" } }
}

struct PlaybackPanelLauncher: View {
    let onSelect: (PlaybackPanelTab) -> Void
    var selection: PlaybackPanelTab?
    var playbackReady = true
    var sourcesReady = true
    var compact = false
    var tabs = PlaybackPanelTab.allCases
    var body: some View {
        HStack(spacing: 8) {
            ForEach(tabs) { tab in
                Button { onSelect(tab) } label: {
                    VStack(spacing: 4) {
                        Image(systemName: tab.icon).font(.body.weight(.semibold))
                        Text(tab.rawValue).font(.caption2.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(selection == tab ? CloudTheme.cyan : .white)
                    .background(selection == tab ? CloudTheme.cyan.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 12))
                    .contentShape(Rectangle())
                }
                .accessibilityAddTraits(selection == tab ? [.isSelected] : [])
                .accessibilityLabel("Open \(tab.rawValue.lowercased()) panel")
                .disabled(tab == .sources ? !sourcesReady : !playbackReady)
                .opacity((tab == .sources ? sourcesReady : playbackReady) ? 1 : 0.55)
            }
        }.buttonStyle(.plain).foregroundStyle(.white)
            .padding(compact ? 4 : 6)
            .background(compact ? .clear : CloudTheme.ink.opacity(0.9), in: RoundedRectangle(cornerRadius: 18))
            .overlay { if !compact { RoundedRectangle(cornerRadius: 18).stroke(.white.opacity(0.12)) } }
    }
}

/// AnimeBox-owned controls over the existing playback engine, shared by inline and fullscreen.
struct PlaybackPanel: View {
    let close: () -> Void
    @ObservedObject var tracks: PlaybackTracks
    let player: PlaybackSession?
    let releaseName: String
    var selectedSource: StreamCandidate?
    let sources: [StreamCandidate]
    let selectedSourceID: String?
    let selectSource: (StreamCandidate) -> Void
    let findSubtitles: () -> Void
    let onReplay: () -> Void
    var pcAudio: [HomePCTrack] = []
    var pcSubtitles: [HomePCTrack] = []
    var selectedPCAudio = -1
    var selectPCAudio: ((HomePCTrack) -> Void)?
    var selectPCSubtitle: ((HomePCTrack) -> Void)?
    var isEnhanced = false
    var playOnPC: (() -> Void)?
    var useOriginal: (() -> Void)?
    let tab: PlaybackPanelTab
    var sidebar = false
    var videoOptions: AnyView?
    @State private var subtitleFilter = ""
    @State private var showSubtitleAdjustments = false
    @State private var requestedOnlineResults = false
    @State private var languageFilter = "all"
    @State private var providerFilter = "all"
    @FocusState private var filterFocused: Bool
    @State private var syncFrame: SyncFrame?
    @State private var speed: Float = 1
    @State private var shouldResumeAfterSync = false
    @AppStorage("playback.videoFit") private var videoFit = "fit"
    @AppStorage("playback.subtitleSize") private var subtitleSize = 20.0
    @AppStorage("playback.subtitlePosition") private var subtitlePosition = 0.9
    @AppStorage("playback.subtitleAlignment") private var subtitleAlignment = "center"
    @AppStorage("playback.subtitleBackgroundOpacity") private var backgroundOpacity = 0.0
    @ObservedObject private var addons = AddonStore.shared
    private var addonEnabled: Bool { addons.installed.contains { $0.kind == .subtitles && $0.enabled } }
    var body: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: sidebar ? 0 : 16, bottomLeadingRadius: sidebar ? 0 : 16,
                                           bottomTrailingRadius: 16, topTrailingRadius: 16)
        VStack(spacing: 0) {
            if let frame = syncFrame {
                SubtitleLineSyncView(tracks: tracks, frame: frame, finish: finishSync)
            } else {
                HStack(spacing: 4) {
                    Text(tab.rawValue).font(.subheadline.weight(.semibold)).accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("playback-inspector-title")
                    Spacer(minLength: 8)
                    if tab == .subtitles {
                        Button { replay(by: -10) } label: {
                            Image(systemName: "gobackward.10").frame(width: 44, height: 44).contentShape(Rectangle())
                        }.accessibilityLabel("Replay last ten seconds")
                        Button { showSubtitleAdjustments.toggle(); filterFocused = false } label: {
                            Image(systemName: "slider.horizontal.3").frame(width: 44, height: 44).contentShape(Rectangle())
                        }.accessibilityLabel("Subtitle sync and appearance")
                    }
                    Button(action: dismissPanel) {
                        Image(systemName: "xmark").frame(width: 44, height: 44).contentShape(Rectangle())
                    }.accessibilityLabel("Close playback panel")
                }
                .padding(.leading, 12)
                Divider().overlay(.white.opacity(0.08))
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        switch tab {
                        case .subtitles: subtitleContent
                        case .audio: audioContent
                        case .sources: sourceContent
                        case .playback: videoContent
                        case .info: technicalContent
                        }
                    }.padding(12)
                }
                .scrollDismissesKeyboard(.interactively)
                .id(showSubtitleAdjustments)
                .accessibilityIdentifier("playback-inspector-results")
            }
        }
        .foregroundStyle(.white)
        .background(CloudTheme.ink)
        .tint(CloudTheme.cyan)
        .buttonStyle(.plain)
        .clipShape(shape)
        .overlay { shape.strokeBorder(.white.opacity(0.12)).allowsHitTesting(false) }
        .onAppear {
            speed = player?.speed ?? 1
            if let selected = tracks.activeSubtitleLanguage, subtitleLanguages.contains(selected) {
                languageFilter = selected
            }
        }
        .task(id: shouldLoadOnlineResults) {
            guard shouldLoadOnlineResults else { return }
            requestedOnlineResults = true
            findSubtitles()
        }
        .onDisappear { finishSync() }
    }

    private var shouldLoadOnlineResults: Bool {
        tab == .subtitles && addonEnabled && !requestedOnlineResults &&
            !tracks.hasAllOnlineResults && !tracks.isFindingSubtitles
    }

    @ViewBuilder private var subtitleContent: some View {
        if showSubtitleAdjustments {
            Button("Back to subtitle results") { showSubtitleAdjustments = false }.frame(minHeight: 44)
            subtitleAdjustments
        } else {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Active subtitles").font(.caption).foregroundStyle(CloudTheme.muted)
                    Text(tracks.selectedSubtitleName).font(.subheadline.weight(.semibold)).lineLimit(2)
                }.frame(maxWidth: .infinity, alignment: .leading)
                if tracks.isLoadingSubtitle { ProgressView().accessibilityLabel("Loading selected subtitles") }
                Button("Off") { tracks.off() }.frame(minWidth: 44, minHeight: 44)
                    .foregroundStyle(tracks.selectedSubtitle == "off" ? CloudTheme.cyan : .white)
                    .accessibilityAddTraits(tracks.selectedSubtitle == "off" ? .isSelected : [])
            }
            Picker("Subtitle language", selection: $languageFilter) {
                Text("All languages").tag("all")
                ForEach(subtitleLanguages, id: \.self) { language in
                    Text(TrackLanguage.name(language)).tag(language)
                }
            }.pickerStyle(.menu)
            ForEach(tracks.embedded.filter { matchesFilter($0.displayName, language: $0.language ?? "und") }) { value in
                choice(value.displayName, detail: ["Embedded", value.codec?.uppercased()].compactMap { $0 }.joined(separator: " · "),
                       selected: tracks.selectedSubtitle == "embedded:" + value.displayName) { tracks.selectEmbedded(value) }
            }
            ForEach(pcSubtitles.filter { matchesFilter($0.name, language: $0.language ?? "und") }) { value in
                choice(value.name, detail: "Embedded · Home PC", selected: tracks.selectedSubtitle == "pc:\(value.index)") { selectPCSubtitle?(value) }
            }
            Text("Online subtitles").font(.subheadline.weight(.semibold))
            HStack(spacing: 8) {
                TextField("Filter subtitle results", text: $subtitleFilter).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .accessibilityLabel("Filter subtitle results").focused($filterFocused).submitLabel(.done).onSubmit { filterFocused = false }
                if tracks.isFindingSubtitles { ProgressView() }
                Button(action: findSubtitles) { Image(systemName: "arrow.clockwise").frame(width: 44, height: 44) }
                    .disabled(tracks.isFindingSubtitles || !addonEnabled).accessibilityLabel("Find online subtitles")
            }.padding(.leading, 12).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
            Picker("Provider", selection: $providerFilter) {
                Text("All providers").tag("all")
                ForEach(addons.installed.filter { $0.kind == .subtitles }) { addon in Text(addon.name).tag(addon.id) }
            }.pickerStyle(.menu).accessibilityLabel("Filter subtitle provider")
            if !tracks.providerStatuses.isEmpty {
                Menu {
                    ForEach(tracks.providerStatuses) { status in Text(status.name + " · " + status.label) }
                } label: {
                    Label("\(tracks.external.count) results · \(tracks.providerStatuses.filter { $0.count != nil || $0.failed }.count)/\(tracks.providerStatuses.count) sources finished", systemImage: "network")
                        .font(.caption).frame(minHeight: 44)
                }.accessibilityLabel("Subtitle provider status")
            }
            ForEach(tracks.external.filter { matchesFilter($0.name ?? "", language: $0.lang) && (providerFilter == "all" || $0.providerID == providerFilter) }) { value in
                choice(TrackLanguage.name(value.lang) + " · " + (value.name ?? "Subtitle \(resultNumber(value.id))"),
                    detail: [value.providerName, value.match?.label ?? "Provided by playback source"].compactMap { $0 }.joined(separator: " · "),
                    selected: tracks.selectedSubtitle == value.id, compact: true) { filterFocused = false; tracks.selectExternal(value) }
            }
            ForEach(tracks.cached.filter { value in !tracks.external.contains { $0.id == value.id } && matchesFilter(value.name ?? "", language: value.language) && (providerFilter == "all" || value.providerID == providerFilter) }) { value in
                choice(TrackLanguage.name(value.language) + " · " + (value.name ?? "Saved subtitle"),
                    detail: [value.providerName, "Saved", value.match?.label ?? "Text track"].compactMap { $0 }.joined(separator: " · "),
                    selected: tracks.selectedSubtitle == value.id, compact: true) { filterFocused = false; tracks.selectCached(value) }
            }
            if tracks.external.isEmpty && tracks.cached.isEmpty && !tracks.isFindingSubtitles {
                Text(addonEnabled ? "No online results yet. Search again or choose an embedded track." : "Enable subtitle providers in Settings → Add-ons.")
                    .font(.footnote).foregroundStyle(CloudTheme.muted)
            }
            if let status = tracks.subtitleStatus { Text(status).font(.footnote).foregroundStyle(CloudTheme.muted) }
        }
        if let error = tracks.error { Text(error).font(.footnote).foregroundStyle(CloudTheme.cyan) }
    }
    private var subtitleLanguages: [String] {
        let values = tracks.embedded.map { $0.language ?? "und" } + pcSubtitles.map { $0.language ?? "und" }
            + tracks.external.map(\.lang) + tracks.cached.map(\.language)
        return Set(values.map { TrackLanguage.normalized($0) ?? $0 }).sorted { TrackLanguage.name($0) < TrackLanguage.name($1) }
    }

    private var technicalContent: some View {
        let info = player?.technicalInfo() ?? PlaybackTechnicalInfo()
        let source: [(String, String)] = selectedSource.map { [("Provider", $0.providerLabel), ("Release", $0.releaseLabel)] }
            ?? [("Release", releaseName)]
        let subtitle = [("Active track", tracks.selectedSubtitleName)] + info.subtitles.filter { $0.0 != "Track" }
        return VStack(alignment: .leading, spacing: 18) {
            technicalSection("Source", source)
            technicalSection("Video", info.video)
            technicalSection("Audio", info.audio)
            technicalSection("Subtitles", subtitle)
        }
    }

    @ViewBuilder private func technicalSection(_ title: String, _ rows: [(String, String)]) -> some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.headline)
                ForEach(rows.indices, id: \.self) { index in
                    LabeledContent(rows[index].0, value: rows[index].1).font(.footnote)
                }
            }
        }
    }

    @ViewBuilder private var subtitleAdjustments: some View {
        if tracks.canAdjustTiming {
            VStack(spacing: 14) {
                SubtitleDelayControls(tracks: tracks)
                Text("Earlier if text appears late. Later if text appears before the dialogue.").font(.caption).foregroundStyle(CloudTheme.muted)
                HStack {
                    if !tracks.subtitleCues.isEmpty {
                        Button("Sync to dialogue") { captureFrame(drift: false) }.frame(minHeight: 44)
                    }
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
        heading("Appearance", detail: "Applies to subtitles during playback.")
        VStack(alignment: .leading, spacing: 12) {
            Text("Text size · \(Int(subtitleSize))")
            Slider(value: $subtitleSize, in: 12...44, step: 1).accessibilityLabel("Subtitle text size")
            Text("Vertical position · \(Int(subtitlePosition * 100))%")
            Slider(value: $subtitlePosition, in: 0.05...0.95, step: 0.01).accessibilityLabel("Subtitle vertical position")
            HStack {
                Button("Top") { subtitlePosition = 0.12 }.frame(maxWidth: .infinity, minHeight: 44)
                Button("Middle") { subtitlePosition = 0.5 }.frame(maxWidth: .infinity, minHeight: 44)
                Button("Bottom") { subtitlePosition = 0.9 }.frame(maxWidth: .infinity, minHeight: 44)
            }
            Picker("Text alignment", selection: $subtitleAlignment) {
                Text("Left").tag("left"); Text("Center").tag("center"); Text("Right").tag("right")
            }.pickerStyle(.segmented)
            SubtitleBackgroundSlider(opacity: $backgroundOpacity)
            Button("Reset appearance") {
                subtitleSize = 20
                subtitlePosition = 0.9
                subtitleAlignment = "center"
                backgroundOpacity = 0
            }.frame(minHeight: 44)
            Text("Placement follows the video picture, including letterboxing. Watch the video above while you adjust.").font(.caption).foregroundStyle(CloudTheme.muted)
        }.padding(16).background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 18))
    }
    @ViewBuilder private var audioContent: some View {
        heading("Audio tracks", detail: "Japanese is preferred when available. Your selection stays in control.")
        if let selectPCAudio {
            ForEach(pcAudio) { value in choice(value.name, detail: "Home PC", selected: selectedPCAudio == value.index) { selectPCAudio(value); dismissPanel() } }
        } else {
            ForEach(Array(tracks.audio.enumerated()), id: \.offset) { _, value in
                choice(value.displayName, detail: "In this video", selected: tracks.selectedAudio == value.displayName) { tracks.selectAudio(value) }
            }
        }
        if tracks.audio.isEmpty && pcAudio.isEmpty { Text("No alternate audio tracks are available.").foregroundStyle(CloudTheme.muted) }
        if let notice = tracks.audioNotice { Text(notice).font(.footnote).foregroundStyle(CloudTheme.cyan) }
    }
    @ViewBuilder private var sourceContent: some View {
        Text(releaseName).font(.caption).foregroundStyle(CloudTheme.muted).lineLimit(2)
        if sources.isEmpty { Text("No online sources are available.").foregroundStyle(CloudTheme.muted) }
        ForEach(Array(sources.enumerated()), id: \.element.id) { index, value in
            choice(value.title.isEmpty ? "Source \(index + 1)" : value.title,
                   detail: value.filename ?? "Direct video", selected: value.id == selectedSourceID, compact: true) { dismissPanel(); selectSource(value) }
        }
    }
    @ViewBuilder private var videoContent: some View {
        heading("Playback speed", detail: "Audio, video and subtitles follow the same playback clock.")
        LazyVGrid(columns: [.init(.adaptive(minimum: 80))], spacing: 8) {
            ForEach([Float(0.75), 1, 1.25, 1.5, 2], id: \.self) { value in
                Button { speed = value; player?.speed = value } label: {
                    Text(String(format: "%g×", value)).font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                        .background(speed == value ? CloudTheme.cyan : .white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
                        .foregroundStyle(speed == value ? CloudTheme.ink : .white)
                }.accessibilityAddTraits(speed == value ? [.isSelected] : [])
            }
        }
        heading("Picture size", detail: "Fit shows the whole frame. Fill crops the edges to fill the screen.")
        choice("Fit", detail: "Original aspect ratio", selected: videoFit == "fit") { videoFit = "fit" }
        choice("Fill", detail: "Crop to screen", selected: videoFit == "fill") { videoFit = "fill" }
        if let playOnPC { Button("Enhance on Home PC") { dismissPanel(); playOnPC() }.frame(minHeight: 44) }
        if isEnhanced, let useOriginal { Button("Use original video") { dismissPanel(); useOriginal() }.frame(minHeight: 44) }
        videoOptions
    }
    private func heading(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) { Text(title).font(.headline); Text(detail).font(.footnote).foregroundStyle(CloudTheme.muted) }
    }
    private func choice(_ title: String, detail: String, selected: Bool, compact: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) { Text(title).font(.subheadline.weight(.semibold)).lineLimit(compact && !selected ? 2 : nil); Text(detail).font(.caption).foregroundStyle(CloudTheme.muted) }
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle").foregroundStyle(selected ? CloudTheme.cyan : CloudTheme.muted)
            }.padding(16).frame(maxWidth: .infinity, minHeight: 56)
                .background(selected ? CloudTheme.cyan.opacity(0.12) : .white.opacity(0.05), in: RoundedRectangle(cornerRadius: 16))
                .overlay { RoundedRectangle(cornerRadius: 16).stroke(selected ? CloudTheme.cyan.opacity(0.6) : .white.opacity(0.08)) }
                .contentShape(RoundedRectangle(cornerRadius: 16))
        }.accessibilityAddTraits(selected ? [.isSelected] : [])
    }
    private func dismissPanel() { finishSync(); close() }
    private func replay(by offset: Double) {
        guard let player else { return }
        onReplay()
        player.seek(to: player.position + offset)
        player.play()
    }

    private func finishSync() {
        if shouldResumeAfterSync { player?.play() }
        shouldResumeAfterSync = false; syncFrame = nil
    }
    private func resultNumber(_ id: String) -> Int { (tracks.external.firstIndex { $0.id == id } ?? 0) + 1 }
    private func matchesFilter(_ name: String, language: String) -> Bool {
        (languageFilter == "all" || !subtitleLanguages.contains(languageFilter) || (TrackLanguage.normalized(language) ?? language) == languageFilter) &&
            (subtitleFilter.isEmpty || (name + " " + TrackLanguage.name(language)).localizedCaseInsensitiveContains(subtitleFilter))
    }
    private func captureFrame(drift: Bool) {
        guard let player else { return }
        let position = player.position
        shouldResumeAfterSync = player.isPlaying
        player.pause()
        syncFrame = SyncFrame(time: position, drift: drift)
    }
}

struct SyncFrame: Identifiable { let id = UUID(); var time: Double; var drift: Bool }
private struct SubtitleLineSyncView: View {
    @ObservedObject var tracks: PlaybackTracks
    let frame: SyncFrame
    let finish: () -> Void
    @State private var query = ""
    private var lines: [SubtitleCue] {
        let rows = tracks.subtitleCues.filter { query.isEmpty || $0.text.localizedCaseInsensitiveContains(query) }
        return Array(rows.sorted { abs($0.start - tracks.timing.subtitleTime(at: frame.time)) < abs($1.start - tracks.timing.subtitleTime(at: frame.time)) }.prefix(80))
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(frame.drift ? "Correct drift" : "Sync to dialogue").font(.headline)
                Spacer()
                Button("Back", action: finish).frame(minWidth: 44, minHeight: 44)
            }
            Text("Video paused at \(PlaybackTimeFormatter.string(frame.time)). Select the line spoken at this moment.").font(.footnote).foregroundStyle(CloudTheme.muted)
            TextField("Search subtitle text", text: $query).accessibilityLabel("Search subtitle text").padding(12).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
            if let error = tracks.error { Text(error).font(.footnote).foregroundStyle(CloudTheme.cyan) }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, cue in
                        Button {
                            if tracks.align(cue: cue, at: frame.time, correctDrift: frame.drift) { finish() }
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(cue.text).foregroundStyle(.white)
                                Text(PlaybackTimeFormatter.string(cue.start)).font(.caption.monospacedDigit()).foregroundStyle(CloudTheme.muted)
                            }.padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
                        }
                    }
                }
            }
        }.padding(16).background(CloudTheme.ink).tint(CloudTheme.cyan)
    }
}

/// Shared by the subtitle inspector and the fullscreen footer.
struct SubtitleDelayControls: View {
    @ObservedObject var tracks: PlaybackTracks

    var body: some View {
        HStack(spacing: 8) {
            Button { tracks.adjustTiming(by: -0.25) } label: {
                Label("Earlier", systemImage: "minus")
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            Text(String(format: "%+.2f s", tracks.timing.offset))
                .font(.subheadline.monospacedDigit())
                .accessibilityIdentifier("subtitle-delay")
            Button { tracks.adjustTiming(by: 0.25) } label: {
                Label("Later", systemImage: "plus")
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
        }
    }
}

struct FullscreenSubtitleAdjustments: View {
    @ObservedObject var tracks: PlaybackTracks
    var close: () -> Void
    @AppStorage("playback.subtitlePosition") private var position = 0.9

    var body: some View {
        HStack(spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { timing; positionSlider }
                VStack(spacing: 0) { timing; positionSlider }
            }
            Button(action: close) {
                Image(systemName: "xmark").frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Close subtitle adjustments")
        }
        .font(.subheadline)
        .padding(.horizontal, 10)
        .background(CloudTheme.ink.opacity(0.95), in: RoundedRectangle(cornerRadius: 14))
        .buttonStyle(.plain)
        .tint(CloudTheme.cyan)
    }

    @ViewBuilder private var timing: some View {
        if tracks.canAdjustTiming {
            SubtitleDelayControls(tracks: tracks)
        } else {
            Text("Delay available for timed text tracks")
                .font(.caption)
                .foregroundStyle(CloudTheme.muted)
        }
    }

    private var positionSlider: some View {
        HStack(spacing: 8) {
            Text("Position")
            Slider(value: $position, in: 0.05...0.95, step: 0.01)
                .frame(minWidth: 96)
                .accessibilityLabel("Subtitle vertical position")
        }
        .frame(minHeight: 44)
    }
}

struct SubtitleBackgroundSlider: View {
    @Binding var opacity: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            LabeledContent("Subtitle background", value: opacity == 0 ? "Off" : opacity.formatted(.percent))
                .font(.subheadline)
            Slider(value: $opacity, in: 0...1, step: 0.05)
                .accessibilityLabel("Subtitle background opacity")
        }
    }
}
