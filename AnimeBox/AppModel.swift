import Foundation
import Network
import Combine

@MainActor
final class AppModel: ObservableObject {
    static let live = AppModel(api: .live)

    let api: CatalogAPI
    let library: LibraryStore
    let playbackProgress: PlaybackProgressStore
    let downloads: EpisodeDownloads
    let watchOrder = GeminiWatchOrderService()
    let gemini = GeminiSettings()
    let watchPlans: WatchPlanStore
    let aniList = AniListSyncManager()

    @Published var refreshRevision = 0
    @Published var featured: [Anime] = []
    @Published var schedule: [Anime] = []
    @Published var newlyAddedEpisodes: [Anime] = []
    @Published var catalog: [Anime] = []
    @Published var isBootstrapping = false
    @Published var isCatalogLoading = false
    @Published var message: AppMessage?

    private var aniListObservation: AnyCancellable?
    private let defaults: UserDefaults
    private var didBootstrap = false
    private var catalogLoadTask: Task<Void, Never>?
    private var aniListAutomaticSyncTask: Task<Void, Never>?
    private var connectivity: NWPathMonitor?
    @Published private(set) var isOffline = false

    init(api: CatalogAPI, defaults: UserDefaults = .standard) {
        self.api = api
        self.defaults = defaults
        watchPlans = WatchPlanStore(defaults: defaults)
        library = LibraryStore(defaults: defaults)
        playbackProgress = PlaybackProgressStore(defaults: defaults)
        downloads = EpisodeDownloads(api: api, defaults: defaults)
        aniListObservation = aniList.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
        library.onChange = { [weak self] in self?.libraryDidChange() }
    }

    func bootstrap(forceRefresh: Bool = false) async {
        guard !didBootstrap else { return }
        didBootstrap = true
        isBootstrapping = true
        async let featuredResult = try? api.catalog(.getMost, fields: visibilityFields, forceRefresh: forceRefresh)
        async let scheduleResult = try? api.catalog(.getAnimeWithDays, fields: visibilityFields, forceRefresh: forceRefresh)
        async let newEpisodesResult = try? api.newlyAddedEpisodes(forceRefresh: forceRefresh)
        let (newFeatured, newSchedule, newEpisodes) = await (featuredResult, scheduleResult, newEpisodesResult)
        featured = newFeatured ?? featured
        schedule = newSchedule ?? schedule
        newlyAddedEpisodes = newEpisodes ?? newlyAddedEpisodes
        isBootstrapping = false
        refreshRevision += 1
        if aniList.isConnected {
            Task { await synchronizeAniList(uploadIfDirty: true, showResult: false) }
        }
        if !isOffline && featured.isEmpty && schedule.isEmpty && newlyAddedEpisodes.isEmpty {
            message = AppMessage(title: "Clouds are quiet", detail: "AniList did not return a catalog. Pull to try again.")
        }
    }

    func monitorConnectivity() {
        guard connectivity == nil else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let isOffline = path.status == .unsatisfied
            Task { @MainActor in
                guard let self else { return }
                let wasOffline = self.isOffline
                self.isOffline = isOffline
                if wasOffline && !isOffline { await self.retryPendingWatchSync() }
            }
        }
        connectivity = monitor
        monitor.start(queue: DispatchQueue(label: "AnimeBox.Connectivity"))
    }

    func retryPendingWatchSync() async {
        guard !isOffline else { return }
        if aniList.hasPendingChanges {
            await synchronizeAniList(uploadIfDirty: true, showResult: false)
        }
    }

    func loadCatalog(force: Bool = false) async {
        if let catalogLoadTask {
            await catalogLoadTask.value
            return
        }
        guard catalog.isEmpty || force else { return }
        isCatalogLoading = true
        // Discover and its assistant share the request across view lifetimes.
        let task = Task {
            defer {
                isCatalogLoading = false
                catalogLoadTask = nil
            }
            do {
                catalog = try await api.catalog(.getAllAnime, fields: visibilityFields, forceRefresh: force)
                library.hydrate(with: catalog)
            } catch is CancellationError {
                return
            } catch let error as URLError where error.code == .cancelled {
                return
            } catch {
                message = AppMessage(error: error)
            }
        }
        catalogLoadTask = task
        await task.value
    }

    func refresh() async {
        didBootstrap = false
        await bootstrap(forceRefresh: true)
    }

    func syncCloudInBackground() async {
        guard !isOffline, aniList.isConnected else { return }
        await synchronizeAniList(uploadIfDirty: true, showResult: false)
    }

    func connectAniList() async -> Bool {
        do {
            try await aniList.connect(library: library, catalog: knownAnime)
            message = AppMessage(
                title: "AniList connected",
                detail: "Your AniList library was downloaded first. Nothing was uploaded during this first connection. Future AnimeBox changes will sync automatically."
            )
            return true
        } catch {
            message = AppMessage(error: error)
            return false
        }
    }

    func syncAniListNow() async {
        guard aniList.isConnected else {
            message = AppMessage(title: "Connect AniList first", detail: "Open the AniList setting and authorize your account.")
            return
        }
        await synchronizeAniList(uploadIfDirty: true, showResult: true)
    }

    func disconnectAniList() {
        aniListAutomaticSyncTask?.cancel()
        aniList.disconnect()
    }

    func applyAniListProgress(to anime: Anime, episodes: [Episode]) {
        guard aniList.isConnected else { return }
        aniList.applyRemoteProgress(to: anime, episodes: episodes, library: library)
    }

    private func libraryDidChange() {
        if aniList.isConnected, !aniList.isApplyingRemote {
            aniList.markDirty(library: library)
            aniListAutomaticSyncTask?.cancel()
            guard aniList.hasPendingChanges else { return }
            aniListAutomaticSyncTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(3))
                guard !Task.isCancelled else { return }
                guard let self else { return }
                self.aniListAutomaticSyncTask = nil
                guard !self.isOffline else { return }
                await self.synchronizeAniList(uploadIfDirty: true, showResult: false)
            }
        }
    }

    private func synchronizeAniList(uploadIfDirty: Bool, showResult: Bool) async {
        do {
            try await aniList.synchronize(library: library, catalog: knownAnime, uploadIfDirty: uploadIfDirty)
            if showResult {
                message = AppMessage(
                    title: "AniList synced",
                    detail: "AniList was downloaded before local statuses and watched-episode progress were uploaded."
                )
            }
        } catch {
            aniList.noteSyncFailure(error)
            if showResult { message = AppMessage(error: error) }
        }
    }

    var knownAnime: [Anime] {
        Array(Dictionary(
            (catalog + featured + schedule + newlyAddedEpisodes + library.favorites + library.recentAnime).map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        ).values)
    }

    var visibilityFields: [String: String] { ["cmode": "0", "hiddenMode": "0"] }
}

struct AppMessage: Identifiable {
    let id = UUID()
    var title: String
    var detail: String

    init(title: String, detail: String) {
        self.title = title
        self.detail = detail
    }

    init(error: Error) {
        title = "Something drifted off course"
        detail = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}
