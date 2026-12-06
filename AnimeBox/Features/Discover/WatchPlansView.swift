import SwiftUI
import WebKit

struct WatchPlansView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var store: WatchPlanStore
    @ObservedObject var library: LibraryStore
    @State private var query = ""
    @State private var removing: WatchPlan?
    @State private var errorMessage: String?

    private var candidates: [Anime] {
        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return Array((library.recentAnime.isEmpty ? model.featured : library.recentAnime).prefix(8))
        }
        return Array(model.catalog.filter { $0.name.localizedCaseInsensitiveContains(query) || ($0.keywords ?? "").localizedCaseInsensitiveContains(query) }.prefix(30))
    }

    var body: some View {
        NavigationStack {
            ZStack {
                CloudBackground()
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 20) {
                        Text("One story. Every part.").font(.title2.bold())
                        Text("Save a researched viewing order and pick up at the next part.")
                            .foregroundStyle(CloudTheme.muted)
                        if store.plans.isEmpty {
                            Label("Start from an anime below, or open Watch order in Related.", systemImage: "list.number")
                                .padding(18).frame(maxWidth: .infinity, alignment: .leading).cloudPanel()
                        }
                        ForEach(store.plans) { plan in
                            NavigationLink {
                                SavedWatchPlanView(planID: plan.id, store: store, library: library)
                            } label: { planCard(plan) }
                            .buttonStyle(.plain)
                            .contextMenu { Button("Remove plan", systemImage: "trash", role: .destructive) { removing = plan } }
                        }
                        SectionHeading(title: query.isEmpty ? "Start a new plan" : "Matching titles")
                        if model.isCatalogLoading { ProgressView("Loading the catalog…") }
                        ForEach(candidates) { anime in
                            NavigationLink { WatchOrderView(anime: anime) } label: { PlannerAnimeLabel(anime: anime) }
                                .buttonStyle(.plain)
                        }
                        if !model.isCatalogLoading && !query.isEmpty && candidates.isEmpty {
                            Text("No matching uploaded titles. Try another title or spelling.").foregroundStyle(CloudTheme.muted)
                        }
                    }
                    .padding(20).padding(.bottom, 100)
                }
            }
            .navigationTitle("Watch Plans")
            .searchable(text: $query, prompt: "Find an anime to plan")
            .task { await model.loadCatalog() }
            .confirmationDialog("Remove this saved plan?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
                Button("Remove plan", role: .destructive) {
                    guard let removing else { return }
                    do { try store.remove(removing.id) } catch { errorMessage = error.localizedDescription }
                    self.removing = nil
                }
            } message: { Text("Your library and episode history will stay saved.") }
            .alert("Could not save change", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK") { errorMessage = nil }
            } message: { Text(errorMessage ?? "") }
        }
    }

    private func planCard(_ plan: WatchPlan) -> some View {
        let required = plan.steps.filter { plan.includeOptional || !$0.isOptional }
        let complete = required.filter { store.isComplete($0, library: library) }.count
        return VStack(alignment: .leading, spacing: 12) {
            PlannerAnimeLabel(anime: plan.anchor)
            Text(plan.mode.title).font(.caption).foregroundStyle(CloudTheme.muted)
            ProgressView(value: Double(complete), total: Double(max(required.count, 1))).tint(CloudTheme.cyan)
            Text("\(complete) of \(required.count) parts complete").font(.caption)
            if let next = store.nextStep(in: plan, library: library) {
                Text("Next: \(next.title)").font(.subheadline.weight(.semibold)).foregroundStyle(CloudTheme.cyan)
            } else { Label("Plan complete", systemImage: "checkmark.seal.fill").foregroundStyle(CloudTheme.cyan) }
        }
        .padding(16).cloudPanel()
    }
}

struct WatchOrderView: View {
    @EnvironmentObject private var model: AppModel
    let anime: Anime
    var related: [Anime] = []
    @State private var mode = WatchOrderMode.chronological
    @State private var proposal: WatchPlan?
    @State private var isThinking = false
    @State private var saved = false
    @State private var errorMessage: String?
    @State private var showingSetup = false
    @State private var researchTask: Task<Void, Never>?

    var body: some View {
        ZStack {
            CloudBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    PlannerAnimeLabel(anime: anime).padding(16).cloudPanel()
                    Text("Your next episode. In the right order.").font(.title2.bold())
                    Text("A guided route through the episodes, movies and specials available here.")
                        .foregroundStyle(CloudTheme.muted)
                    Picker("Viewing preference", selection: $mode) {
                        ForEach(WatchOrderMode.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.menu).disabled(isThinking)
                    Button(action: startResearch) {
                        Label(isThinking ? "Building your plan…" : "Build my watch plan", systemImage: "sparkle.magnifyingglass")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(PrimaryCapsuleStyle()).disabled(isThinking)
                    Text("Sends related titles and episode names to Gemini. Your watch history stays on this device. Google API charges may apply.")
                        .font(.caption).foregroundStyle(CloudTheme.muted)
                    if isThinking { ProgressView("Checking episode lists and story order…").frame(maxWidth: .infinity).padding(.vertical, 20) }
                    if let errorMessage {
                        Text(errorMessage).foregroundStyle(CloudTheme.coral)
                        Button("Gemini settings") { showingSetup = true }.frame(minHeight: 44)
                        Link("View Google project limits", destination: URL(string: "https://aistudio.google.com/rate-limit")!)
                            .frame(minHeight: 44)
                    }
                    if let proposal {
                        Text("Your watch route").font(.title2.bold())
                        Text(proposal.guide).font(.subheadline).foregroundStyle(CloudTheme.muted).lineLimit(3)
                        WatchPlanStepsView(plan: proposalBinding(proposal), library: model.library)
                        DisclosureGroup("Sources & notes") { WatchResearchView(plan: proposal).padding(.top, 12) }

                    }
                }
                .padding(20).padding(.bottom, 80)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let proposal, !isThinking {
                VStack(spacing: 8) {
                    Button {
                        do { try model.watchPlans.save(self.proposal ?? proposal); saved = true }
                        catch { errorMessage = error.localizedDescription }
                    } label: {
                        Label("Use this watch route", systemImage: "play.fill")
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }.buttonStyle(PrimaryCapsuleStyle())
                    Text("Review the route before starting. Sources and uncertainties are in the notes.")
                        .font(.caption).foregroundStyle(CloudTheme.muted)
                }.padding(16).background(.ultraThinMaterial)
            }
        }
        .navigationDestination(isPresented: $saved) {
            if let proposal { SavedWatchPlanView(planID: proposal.id, store: model.watchPlans, library: model.library) }
        }
        .navigationTitle("Watch order")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Gemini settings", systemImage: "gearshape") { showingSetup = true } } }
        .sheet(isPresented: $showingSetup) { GeminiSetupView(settings: model.gemini) }
        .onChange(of: mode) { _, _ in proposal = nil; saved = false; errorMessage = nil }
        .onDisappear { researchTask?.cancel() }
    }

    private func proposalBinding(_ fallback: WatchPlan) -> Binding<WatchPlan> {
        Binding(get: { proposal ?? fallback }, set: { proposal = $0; saved = false })
    }

    private func startResearch() {
        guard !isThinking else { return }
        guard model.gemini.isConfigured else { showingSetup = true; return }
        isThinking = true
        researchTask = Task { await research() }
    }

    private func research() async {
        proposal = nil
        errorMessage = nil
        saved = false
        defer { isThinking = false }
        do {
            let key = try model.gemini.apiKey()
            await model.loadCatalog()
            var context = related
            if context.isEmpty, let detail = try? await model.api.animeDetail(id: anime.id) {
                context = (try? await model.api.relatedAnime(animeID: anime.id, relatedID: detail.summary?.relatedID)) ?? []
            }
            try Task.checkCancellation()
            let inventory = try await WatchPlannerEntry.load(anime: anime, related: context, api: model.api)
            try Task.checkCancellation()
            let result = try await model.watchOrder.research(anime: anime, related: context, mode: mode,
                catalog: model.knownAnime, episodeCatalog: inventory, apiKey: key)
            try Task.checkCancellation()
            proposal = result
        } catch is CancellationError {
        } catch let error as URLError where error.code == .cancelled {
        } catch { errorMessage = error.localizedDescription }
    }
}

struct SavedWatchPlanView: View {
    @EnvironmentObject private var model: AppModel
    let planID: String
    @ObservedObject var store: WatchPlanStore
    @ObservedObject var library: LibraryStore
    @State private var errorMessage: String?

    var body: some View {
        ZStack {
            CloudBackground()
            if let plan = store.plans.first(where: { $0.id == planID }) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        PlannerAnimeLabel(anime: plan.anchor)
                        Text(plan.mode.title).foregroundStyle(CloudTheme.muted)
                        if !plan.isGuided {
                            Label("This older plan covers whole titles. Rebuild it below for episode-by-episode guidance.", systemImage: "arrow.triangle.2.circlepath")
                                .font(.subheadline).foregroundStyle(CloudTheme.muted)
                        }
                        WatchPlanStepsView(plan: Binding(get: { store.plans.first(where: { $0.id == planID }) ?? plan }, set: { updated in
                            do { try store.update(planID) { $0 = updated } } catch { errorMessage = error.localizedDescription }
                        }), library: library, savedPlanID: planID)
                        DisclosureGroup("Saved research and sources") { WatchResearchView(plan: plan).padding(.top, 12) }
                        NavigationLink { WatchOrderView(anime: plan.anchor) } label: {
                            Label("Research another order", systemImage: "arrow.triangle.2.circlepath").frame(minHeight: 44)
                        }
                    }
                    .padding(20).padding(.bottom, 80)
                }
            }
        }
        .navigationTitle("Your watch plan").navigationBarTitleDisplayMode(.inline)
        .alert("Could not save change", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK") { errorMessage = nil }
        } message: { Text(errorMessage ?? "") }
    }
}

private struct WatchPlanStepsView: View {
    @EnvironmentObject private var model: AppModel
    @Binding var plan: WatchPlan
    @ObservedObject var library: LibraryStore
    var savedPlanID: String? = nil
    @State private var matching: WatchPlanStep?
    @State private var playing: WatchPlanStep?

    private var active: [WatchPlanStep] { plan.steps.filter { plan.includeOptional || !$0.isOptional } }
    private var next: WatchPlanStep? { model.watchPlans.nextStep(in: plan, library: library) }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if plan.steps.contains(where: \.isOptional) {
                Toggle("Include optional extras", isOn: $plan.includeOptional).tint(CloudTheme.cyan)
            }
            if let next {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Label(savedPlanID == nil ? "START HERE" : "WATCH NOW", systemImage: "play.circle.fill")
                            .font(.caption.weight(.bold)).foregroundStyle(CloudTheme.cyan)
                        Spacer()
                        Text("Step \((active.firstIndex(where: { $0.id == next.id }) ?? 0) + 1) of \(active.count)")
                            .font(.caption).foregroundStyle(CloudTheme.muted)
                    }
                    if let anime = next.anime { PlannerAnimeLabel(anime: anime) }
                    else { Text(next.title).font(.headline) }
                    Text(next.episodeInstruction).font(.title3.bold())
                    if let episodes = next.episodes {
                        let watched = episodes.filter { library.isSeen($0) }.count
                        ProgressView(value: Double(watched), total: Double(episodes.count)).tint(CloudTheme.cyan)
                        Text("\(watched) of \(episodes.count) episodes watched").font(.caption).foregroundStyle(CloudTheme.muted)
                    }
                    if savedPlanID != nil, next.anime != nil {
                        Button { playing = next } label: {
                            Label("Continue watching", systemImage: "play.fill").frame(maxWidth: .infinity, minHeight: 48)
                        }.buttonStyle(PrimaryCapsuleStyle())
                    }
                    if let index = active.firstIndex(where: { $0.id == next.id }), index + 1 < active.count {
                        let following = active[index + 1]
                        Divider()
                        Text("THEN").font(.caption.weight(.bold)).foregroundStyle(CloudTheme.muted)
                        Text(following.anime?.name ?? following.title).font(.subheadline.weight(.semibold))
                        Text(following.episodeInstruction).font(.subheadline).foregroundStyle(CloudTheme.muted)
                        if next.episodes != nil {
                            Text("The player stops at this step's last episode and offers your next step.")
                                .font(.caption).foregroundStyle(CloudTheme.muted)
                        }
                    }
                }
                .padding(18).cloudPanel()
            } else {
                Label("Your watch route is complete", systemImage: "checkmark.seal.fill")
                    .font(.headline).foregroundStyle(CloudTheme.cyan).padding(.vertical, 12)
            }
            Text("Your route").font(.title3.bold())
            ForEach(Array(active.enumerated()), id: \.element.id) { index, step in
                routeRow(step, number: index + 1)
            }
            if !plan.includeOptional {
                let optional = plan.steps.filter(\.isOptional)
                if !optional.isEmpty {
                    DisclosureGroup("Optional extras · \(optional.count) skipped") {
                        ForEach(optional) { step in routeRow(step, number: nil).padding(.top, 8) }
                    }.font(.subheadline)
                }
            }
        }
        .sheet(item: $matching) { step in
            WatchTitleMatchView(step: step, catalog: model.knownAnime) { anime in
                guard let index = plan.steps.firstIndex(where: { $0.id == step.id }) else { return }
                plan.steps[index].anime = anime
            }
        }
        .fullScreenCover(item: $playing) { step in
            PlanPlaybackView(step: step)
        }
    }

    private func routeRow(_ step: WatchPlanStep, number: Int?) -> some View {
        let complete = model.watchPlans.isComplete(step, library: library)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                if let number {
                    Group {
                        if complete { Image(systemName: "checkmark.circle.fill") }
                        else { Text("\(number)").font(.headline.monospacedDigit()) }
                    }
                    .foregroundStyle(CloudTheme.cyan).frame(width: 28, height: 32)
                    .accessibilityLabel(complete ? "Step \(number), complete" : "Step \(number)")
                }
                if let anime = step.anime {
                    RemoteArtwork(url: anime.imageURL).frame(width: 40, height: 56)
                        .clipShape(RoundedRectangle(cornerRadius: 8)).accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(step.anime?.name ?? step.title).font(.subheadline.weight(.semibold))
                    Text(step.episodeInstruction).font(.subheadline).foregroundStyle(CloudTheme.cyan)
                    if step.isOptional { Text("Optional").font(.caption).foregroundStyle(CloudTheme.muted) }
                }
            }
            if !step.reason.isEmpty { Text(step.reason).font(.caption).foregroundStyle(CloudTheme.muted) }
            if savedPlanID != nil {
                HStack {
                    if step.anime != nil {
                        Button("Watch this step") { playing = step }.frame(minHeight: 44)
                    } else {
                        Button("Match title") { matching = step }.frame(minHeight: 44)
                    }
                    Spacer()
                    Button(complete ? "Mark incomplete" : "I've watched this") {
                        guard let index = plan.steps.firstIndex(where: { $0.id == step.id }) else { return }
                        plan.steps[index].completionOverride = !complete
                    }.frame(minHeight: 44)
                }.font(.caption.weight(.semibold))
            }
        }.padding(16).cloudPanel()
    }
}

private struct WatchTitleMatchView: View {
    @Environment(\.dismiss) private var dismiss
    let step: WatchPlanStep
    let catalog: [Anime]
    let select: (Anime) -> Void
    @State private var query = ""

    private var matches: [Anime] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return Array(catalog.filter { term.isEmpty || $0.name.localizedCaseInsensitiveContains(term) }.prefix(50))
    }
    var body: some View {
        NavigationStack {
            List {
                Section { Text("Choose the uploaded title for \(step.title). Similar names may be different seasons or adaptations.") }
                ForEach(matches) { anime in
                    Button { select(anime); dismiss() } label: { PlannerAnimeLabel(anime: anime) }.buttonStyle(.plain)
                }
                if matches.isEmpty { Text("No uploaded titles match this search. Leave this step unmatched if it is missing.") }
            }
            .navigationTitle("Match uploaded title").navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "Search the uploaded catalog")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

private struct WatchResearchView: View {
    let plan: WatchPlan
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Gemini research").font(.title2.bold())
            Text(plan.researchedAt, style: .date).font(.caption).foregroundStyle(CloudTheme.muted)
            Text(.init(plan.guide)).textSelection(.enabled)
                .environment(\.openURL, OpenURLAction { WatchSource.isWebURL($0) ? .systemAction : .discarded })
            ForEach(Array(plan.cautions.enumerated()), id: \.offset) { _, caution in
                Label(caution, systemImage: "info.circle").font(.subheadline).foregroundStyle(.orange)
            }
            Text("Sources").font(.headline)
            ForEach(plan.sources) { source in
                Link(destination: source.url) { Label(source.title, systemImage: "arrow.up.right.square").frame(minHeight: 44, alignment: .leading) }
            }
            GoogleSearchSuggestions(html: plan.searchSuggestions).frame(height: 160)
            Text("AI-researched guidance can contain mistakes. Source citations show where Gemini looked; they do not guarantee that an order is correct.")
                .font(.caption).foregroundStyle(CloudTheme.muted)
        }
    }
}

private struct GoogleSearchSuggestions: UIViewRepresentable {
    let html: String
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        return view
    }
    func updateUIView(_ uiView: WKWebView, context: Context) {
        guard context.coordinator.loadedHTML != html else { return }
        context.coordinator.loadedHTML = html
        uiView.loadHTMLString(html, baseURL: URL(string: "https://www.google.com"))
    }
    final class Coordinator: NSObject, WKNavigationDelegate {
        var loadedHTML: String?
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if navigationAction.navigationType == .linkActivated {
                if let url = navigationAction.request.url, WatchSource.isWebURL(url) { UIApplication.shared.open(url) }
                decisionHandler(.cancel)
            } else { decisionHandler(navigationAction.request.url?.scheme == "about" ? .allow : .cancel) }
        }
    }
}

struct GeminiSetupView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var settings: GeminiSettings
    @State private var key = ""
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Use your personal Gemini API key to research watch orders with web sources. The key is saved in this device's Keychain and is never bundled into the app.")
                    Text("The planner supports free-tier projects with available model and search quota. Each plan uses two requests. Google applies daily and per-minute limits.")
                        .font(.subheadline)
                    Link("Open Google AI Studio", destination: URL(string: "https://aistudio.google.com/apikey")!)
                    Link("Check project limits", destination: URL(string: "https://aistudio.google.com/rate-limit")!)
                    SecureField(settings.isConfigured ? "Replace API key" : "Gemini API key", text: $key)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("Save key") {
                        do { try settings.save(key); key = ""; dismiss() } catch { errorMessage = error.localizedDescription }
                    }.disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } footer: {
                    Text("Related anime titles and episode names are sent to Google to build your route. Your account and watch history stay on this device. Google applies your project's quota, billing configuration and data policies.")
                }
                if settings.isConfigured {
                    Section {
                        Label("Personal key saved", systemImage: "checkmark.shield")
                        Button("Remove key", role: .destructive) {
                            do { try settings.remove(); dismiss() } catch { errorMessage = error.localizedDescription }
                        }
                    }
                }
                if let errorMessage { Text(errorMessage).foregroundStyle(.red) }
            }
            .navigationTitle("Gemini watch planner").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onDisappear { key = "" }
        }
    }
}

private struct PlannerAnimeLabel: View {
    let anime: Anime
    var body: some View {
        HStack(spacing: 14) {
            RemoteArtwork(url: anime.imageURL).frame(width: 54, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 10)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(anime.name).font(.headline).multilineTextAlignment(.leading)
                Text(anime.subtitle).font(.caption).foregroundStyle(CloudTheme.muted)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}

private struct PlanPlaybackView: View {
    @EnvironmentObject private var model: AppModel
    let step: WatchPlanStep
    @State private var episode: Episode?
    @State private var episodes: [Episode] = []
    @State private var fullCatalog: [Episode] = []
    @State private var offline = false
    @State private var errorMessage: String?
    @State private var retry = UUID()

    var body: some View {
        Group {
            if let episode, let anime = step.anime {
                PlayerSheet(anime: anime, initialEpisode: episode, episodes: episodes, library: model.library,
                    progressStore: model.playbackProgress, downloadedPlayback: offline,
                    watchPlanBoundary: step.episodes == nil ? nil : step.episodeInstruction, watchStatusEpisodes: offline ? nil : fullCatalog)
            } else {
                VStack(spacing: 16) {
                    if let errorMessage {
                        Text(errorMessage)
                        Button("Try again") { retry = UUID() }.frame(minHeight: 44)
                    } else { ProgressView("Finding your next episode…") }
                }.padding(24)
            }
        }
        .task(id: retry) {
            guard let anime = step.anime else { return }
            errorMessage = nil
            let detail = try? await model.api.animeDetail(id: anime.id)
            guard !Task.isCancelled else { return }
            fullCatalog = detail?.episodes ?? model.downloads.records.values.filter {
                $0.anime.id == anime.id && model.downloads.localURL(for: $0.id) != nil
            }.sorted { $0.catalogPosition < $1.catalogPosition }.map(\.episode)
            offline = detail == nil
            if let selected = step.episodes {
                let available = Dictionary(fullCatalog.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                guard selected.allSatisfy({ available[$0.id] != nil }) else {
                    errorMessage = "Some episodes in this step are unavailable. Connect to reload them or download the complete step first."
                    return
                }
                // The player and its full-screen queue receive only this step's range.
                episodes = selected.reversed().compactMap { available[$0.id] }
            } else { episodes = fullCatalog }
            episode = model.playbackProgress.episodeToContinue(in: episodes, library: model.library) ?? episodes.last
            if episode == nil { errorMessage = "No playable episodes are available for this step." }
        }
    }
}

struct ContinueWatchPlanCard: View {
    @ObservedObject var store: WatchPlanStore
    @ObservedObject var library: LibraryStore
    var body: some View {
        if let plan = store.plans.first(where: { store.nextStep(in: $0, library: library) != nil }),
           let next = store.nextStep(in: plan, library: library) {
            NavigationLink { SavedWatchPlanView(planID: plan.id, store: store, library: library) } label: {
                VStack(alignment: .leading, spacing: 8) {
                    Label("CONTINUE YOUR WATCH PLAN", systemImage: "list.number").font(.caption.weight(.bold))
                    Text(plan.title).font(.headline)
                    Text("\(next.anime?.name ?? next.title) · \(next.episodeInstruction)").font(.subheadline)
                }
                .foregroundStyle(CloudTheme.cyan).frame(maxWidth: .infinity, alignment: .leading)
                .padding(18).cloudPanel()
            }.buttonStyle(.plain).padding(.horizontal, 20)
        }
    }
}
