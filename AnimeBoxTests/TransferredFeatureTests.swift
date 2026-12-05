import XCTest
import UIKit
import SwiftUI
@testable import AnimeBox

final class AnimeBoxTests: XCTestCase {
    @MainActor
    private func downloadRowHeight<V: View>(_ view: V, model: AppModel, typeSize: DynamicTypeSize = .large) -> CGFloat {
        let host = UIHostingController(rootView: view.environmentObject(model).environment(\.dynamicTypeSize, typeSize))
        host.loadViewIfNeeded()
        return host.sizeThatFits(in: CGSize(width: 343, height: 2000)).height
    }

    @MainActor
    func testMissingDownloadRowMatchesNormalEpisodeHeightAndAllowsLargerText() {
        let suite = "AnimeBoxTests.compactMissing.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = AppModel(api: .live, defaults: defaults)
        let anime = Anime(id: "series", name: "Series")
        let episode = Episode(id: "25", name: "Episode 25", filer: "1")
        let normal = EpisodeRow(anime: anime, episode: episode, library: model.library, progressStore: model.playbackProgress, onOpen: {})
        let missing = MissingEpisodeDownloadRow(downloads: model.downloads, anime: anime, episode: episode, catalog: [episode])
        let normalHeight = downloadRowHeight(normal, model: model)
        let missingHeight = downloadRowHeight(missing, model: model)
        XCTAssertEqual(missingHeight, normalHeight, accuracy: 1, "Missing episodes should occupy the normal episode row footprint")
        XCTAssertGreaterThan(downloadRowHeight(missing, model: model, typeSize: .accessibility3), missingHeight,
                             "Large text must grow the row rather than clip inside a fixed height")
    }

    @MainActor
    func testCompactActivityAndCollapsedBatchFitNormalEpisodeRowHeight() throws {
        let suite = "AnimeBoxTests.compactActivity.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let anime = Anime(id: "series", name: "Series")
        let episodes = (1...3).reversed().map { Episode(id: String($0), name: "Episode \($0)") }
        let record = EpisodeDownload(anime: anime, episode: episodes[2], catalogPosition: 2, finalCanonEpisode: nil, status: .ready)
        defaults.set(try JSONEncoder().encode([record.id: record]), forKey: "downloads.episodes")
        let model = AppModel(api: .live, defaults: defaults)
        model.downloads.rememberCatalog(episodes, for: anime.id)
        let normal = EpisodeRow(anime: anime, episode: record.episode, library: model.library, progressStore: model.playbackProgress, onOpen: {})
        let normalHeight = downloadRowHeight(normal, model: model)
        let saved = CompactDownloadActivityRow(record: record, downloads: model.downloads, onRemove: { _ in }, onShowError: { _ in })
        XCTAssertLessThanOrEqual(downloadRowHeight(saved, model: model), normalHeight)
        let missing = MissingEpisodeDownloadRow(downloads: model.downloads, anime: anime, episode: episodes[0], catalog: episodes, compact: true)
        XCTAssertLessThanOrEqual(downloadRowHeight(missing, model: model), normalHeight)
        var failedRecord = record
        failedRecord.status = .failed
        failedRecord.failure = "The connection was lost. Try again when you’re online."
        let failed = CompactDownloadActivityRow(record: failedRecord, downloads: model.downloads, onRemove: { _ in }, onShowError: { _ in })
        let failedHeight = downloadRowHeight(failed, model: model)
        XCTAssertLessThanOrEqual(failedHeight, normalHeight, "Error details should not expand every activity card")
        XCTAssertGreaterThan(downloadRowHeight(failed, model: model, typeSize: .accessibility3), failedHeight)
        let batch = DownloadNextBatchCard(downloads: model.downloads, anime: anime)
        XCTAssertLessThanOrEqual(downloadRowHeight(batch, model: model), normalHeight + 8,
                                 "Collapsed batch controls should stay compact until options are expanded")
    }

    @MainActor
    func testResetAnimeWatchStatePersistsAndSurvivesStaleSync() throws {
        let suite = "AnimeBoxTests.rewatch.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let library = LibraryStore(defaults: defaults)
        let progress = PlaybackProgressStore(defaults: defaults)
        let anime = Anime(id: "show", name: "Series")
        let other = Anime(id: "other", name: "Other series")
        let first = Episode(id: "first", name: "Episode 1")
        let tracked = Episode(id: "tracked", name: "Episode 2")
        let unseen = Episode(id: "unseen", name: "Episode 3")
        let unrelated = Episode(id: "other1", name: "Episode 1")
        library.markSeen(first, anime: anime)
        library.markSeen(tracked, anime: anime)
        library.markSeen(unrelated, anime: other)
        library.setCategory(.watched, for: anime)
        progress.save(episodeID: first.id, position: 300, duration: 1200)
        progress.save(episodeID: tracked.id, position: 400, duration: 1200)
        progress.save(episodeID: unrelated.id, position: 500, duration: 1200)
        let staleBackup = try library.backupData()
        var notifications = 0
        library.onChange = { notifications += 1 }
        let cleared = library.resetWatched(for: anime, episodeIDs: [first.id, unseen.id])
        progress.clear(episodeIDs: cleared)
        XCTAssertEqual(cleared, [first.id, tracked.id, unseen.id])
        XCTAssertEqual(notifications, 1, "Bulk reset should schedule one sync")
        XCTAssertFalse(library.isSeen(first))
        XCTAssertFalse(library.isSeen(tracked))
        XCTAssertTrue(library.isSeen(unrelated))
        XCTAssertEqual(library.category(for: anime), .watchingNow)
        XCTAssertNil(progress.progress(for: first.id))
        XCTAssertNil(progress.progress(for: tracked.id))
        XCTAssertNotNil(progress.progress(for: unrelated.id))
        let restored = LibraryStore(defaults: defaults)
        XCTAssertEqual(restored.highestWatchedEpisode(forAnimeID: anime.id), 0, "AniList needs an explicit zero, not an omitted update")
        XCTAssertTrue(restored.watchedAnimeIDs.contains(anime.id))
        try restored.mergeBackup(staleBackup, catalog: [anime, other])
        restored.mergeAniListProgress(3, anime: anime, episodes: [first, tracked, unseen])
        XCTAssertFalse(restored.isSeen(first))
        XCTAssertFalse(restored.isSeen(tracked))
        XCTAssertFalse(restored.isSeen(unseen))
        restored.markSeen(first, anime: anime)
        XCTAssertEqual(restored.highestWatchedEpisode(forAnimeID: anime.id), 1)
        XCTAssertEqual(LibraryStore(defaults: defaults).highestWatchedEpisode(forAnimeID: anime.id), 1)
    }

    @MainActor
    func testRewatchKeepsFavoriteCategory() {
        let suite = "AnimeBoxTests.rewatchFavorite.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let library = LibraryStore(defaults: defaults)
        let anime = Anime(id: "favorite", name: "Favorite")
        library.setCategory(.favorites, for: anime)
        library.resetWatched(for: anime, episodeIDs: ["1"])
        XCTAssertEqual(library.category(for: anime), .favorites)
    }

    func testNonFillerDownloadSelectionSkipsActiveAndReadyButIncludesFailures() {
        let anime = Anime(id: "show", name: "Series")
        let episodes = [
            Episode(id: "canon", name: "Episode 1"),
            Episode(id: "filler", name: "Episode 2", filer: "1"),
            Episode(id: "failed", name: "Episode 3"),
            Episode(id: "ready", name: "Episode 4"),
            Episode(id: "active", name: "Episode 5"),
            Episode(id: "preparing", name: "Episode 6")
        ]
        let records = Dictionary(uniqueKeysWithValues: zip(episodes.dropFirst(2), [EpisodeDownload.Status.failed, .ready, .downloading, .preparing]).map {
            ($0.0.id, EpisodeDownload(anime: anime, episode: $0.0, catalogPosition: 0, finalCanonEpisode: nil, status: $0.1))
        })
        XCTAssertEqual(DownloadEpisodeSelection.eligibleIDs(in: episodes, records: records), ["canon", "filler", "failed"])
        XCTAssertEqual(DownloadEpisodeSelection.eligibleIDs(in: episodes, records: records, excludingFillers: true), ["canon", "failed"])
        XCTAssertEqual(DownloadEpisodeSelection.eligibleIDs(in: Array(episodes[1...3]), records: records, excludingFillers: true), ["failed"], "A range must not select episodes outside it")
        XCTAssertTrue(DownloadEpisodeSelection.eligibleIDs(in: [], records: records, excludingFillers: true).isEmpty)
    }

    @MainActor
    func testBulkDownloadRemovalIsScopedPersistentAndKeepsWatchHistory() throws {
        let suite = "AnimeBoxTests.removeSeries.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        let directory = URL.homeDirectory.appending(path: "tmp/" + suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let anime = Anime(id: "anime", name: "Series")
        let other = Anime(id: "other", name: "Other series")
        let episode = Episode(id: "ready", name: "Episode 1")
        let package = directory.appending(path: "stream.movpkg")
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
        try Data([1]).write(to: package.appending(path: "segment.ts"))
        let relativePackage = String(package.path.dropFirst(URL.homeDirectory.path.count + 1))
        let records = [
            EpisodeDownload(anime: anime, episode: episode, catalogPosition: 0, finalCanonEpisode: nil, status: .ready, relativePath: "ready.mp4"),
            EpisodeDownload(anime: anime, episode: Episode(id: "stream", name: "Episode 2"), catalogPosition: 1, finalCanonEpisode: nil, status: .ready, relativePath: relativePackage, isHLS: true),
            EpisodeDownload(anime: anime, episode: Episode(id: "failed", name: "Episode 3"), catalogPosition: 2, finalCanonEpisode: nil, status: .failed),
            EpisodeDownload(anime: anime, episode: Episode(id: "preparing", name: "Episode 4"), catalogPosition: 3, finalCanonEpisode: nil, status: .preparing),
            EpisodeDownload(anime: anime, episode: Episode(id: "active", name: "Episode 5"), catalogPosition: 4, finalCanonEpisode: nil, status: .downloading),
            EpisodeDownload(anime: other, episode: Episode(id: "other", name: "Episode 1"), catalogPosition: 0, finalCanonEpisode: nil, status: .ready, relativePath: "other.mp4")
        ]
        try Data([1]).write(to: directory.appending(path: "ready.mp4"))
        try Data([2]).write(to: directory.appending(path: "other.mp4"))
        defaults.set(try JSONEncoder().encode(Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0) })), forKey: "downloads.episodes")
        let library = LibraryStore(defaults: defaults)
        library.markSeen(episode, anime: anime)
        library.setCategory(.watched, for: anime)
        let progress = PlaybackProgressStore(defaults: defaults)
        progress.save(episodeID: episode.id, position: 700, duration: 1500)
        let downloads = EpisodeDownloads(api: .live, defaults: defaults, directory: directory)
        try downloads.removeAll(forAnimeID: anime.id)
        XCTAssertEqual(Set(downloads.records.keys), ["other"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appending(path: "ready.mp4").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: package.path))
        XCTAssertNotNil(downloads.localURL(for: "other"))
        XCTAssertEqual(Set(EpisodeDownloads(api: .live, defaults: defaults, directory: directory).records.keys), ["other"])
        XCTAssertTrue(LibraryStore(defaults: defaults).isSeen(episode))
        XCTAssertEqual(LibraryStore(defaults: defaults).category(for: anime), .watched)
        XCTAssertEqual(PlaybackProgressStore(defaults: defaults).progress(for: episode.id)?.position, 700)
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let staleTask = session.downloadTask(with: URL(string: "https://example.invalid/video.mp4")!)
        staleTask.taskDescription = records[4].transferID.uuidString
        downloads.urlSession(session, task: staleTask, didCompleteWithError: URLError(.cancelled))
        XCTAssertNil(downloads.records["active"], "Late transfer callbacks must not recreate deleted episodes")
        try downloads.removeAll(forAnimeID: anime.id)
        XCTAssertEqual(Set(downloads.records.keys), ["other"], "Repeated deletion is harmless")
    }

    @MainActor
    func testBulkDownloadRemovalKeepsUndeletableRecordsAndContinues() throws {
        let suite = "AnimeBoxTests.removeSeriesFailure.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        let directory = URL.temporaryDirectory.appending(path: suite)
        let locked = directory.appending(path: "locked")
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
        try Data([1]).write(to: locked.appending(path: "blocked.mp4"))
        try Data([2]).write(to: directory.appending(path: "removable.mp4"))
        let anime = Anime(id: "anime", name: "Series")
        let blocked = EpisodeDownload(anime: anime, episode: Episode(id: "blocked", name: "Episode 1"), catalogPosition: 0, finalCanonEpisode: nil,
                                      status: .ready, relativePath: "locked/blocked.mp4")
        let removable = EpisodeDownload(anime: anime, episode: Episode(id: "removable", name: "Episode 2"), catalogPosition: 1, finalCanonEpisode: nil,
                                        status: .ready, relativePath: "removable.mp4")
        defaults.set(try JSONEncoder().encode([blocked.id: blocked, removable.id: removable]), forKey: "downloads.episodes")
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
        let downloads = EpisodeDownloads(api: .live, defaults: defaults, directory: directory)
        XCTAssertThrowsError(try downloads.removeAll(forAnimeID: anime.id)) { error in
            guard case DownloadError.removalFailed(let count, _) = error else { return XCTFail("Expected partial removal error") }
            XCTAssertEqual(count, 1)
        }
        XCTAssertNotNil(downloads.records[blocked.id])
        XCTAssertNil(downloads.records[removable.id])
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appending(path: "removable.mp4").path))
        XCTAssertEqual(Set(EpisodeDownloads(api: .live, defaults: defaults, directory: directory).records.keys), [blocked.id])
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)
        try downloads.removeAll(forAnimeID: anime.id)
        XCTAssertTrue(downloads.records.isEmpty)
    }

    func testDownloadCatalogKeepsRealGapsAndLimitsTheSavedSpan() {
        let anime = Anime(id: "show", name: "Series")
        let catalog = (1...150).reversed().map { Episode(id: String($0), name: "Episode \($0)", filer: $0 == 25 ? "1" : nil) }
        let records = [20, 24, 26, 50].map { number in
            EpisodeDownload(anime: anime, episode: catalog.first { $0.id == String(number) }!, catalogPosition: 150 - number, finalCanonEpisode: nil, status: .ready)
        }
        let span = DownloadEpisodeCatalog.savedSpan(in: catalog, records: records)
        XCTAssertEqual(span.first?.id, "50")
        XCTAssertEqual(span.last?.id, "20")
        XCTAssertEqual(span.count, 31)
        XCTAssertTrue(span.first { $0.id == "25" }?.isFiller == true)
        XCTAssertTrue(span.contains { $0.id == "23" }, "A missing canon episode stays in the sequence")
        XCTAssertEqual(DownloadEpisodeCatalog.merge(catalog + [catalog[0]], records: records).count, 150)
        XCTAssertEqual(DownloadEpisodeCatalog.rangeSummary(records.map(\.episode)), "20, 24, 26, 50")
        XCTAssertEqual(DownloadEpisodeCatalog.rangeSummary([Episode(id: "special", name: "Special")]), "1 special")
        XCTAssertTrue(DownloadEpisodeCatalog.savedSpan(in: catalog, records: []).isEmpty)
    }

    func testNextDownloadBatchAfterFiftySkipsFillersAndExistingTransfers() {
        let anime = Anime(id: "show", name: "Series")
        let catalog = (1...150).reversed().map { Episode(id: String($0), name: "Episode \($0)", filer: [52, 55].contains($0) ? "1" : nil) }
        var records = (1...50).map { number in
            EpisodeDownload(anime: anime, episode: catalog.first { $0.id == String(number) }!, catalogPosition: 150 - number, finalCanonEpisode: nil, status: .ready)
        }
        records.append(EpisodeDownload(anime: anime, episode: catalog.first { $0.id == "51" }!, catalogPosition: 99, finalCanonEpisode: nil, status: .downloading))
        records.append(EpisodeDownload(anime: anime, episode: catalog.first { $0.id == "53" }!, catalogPosition: 97, finalCanonEpisode: nil, status: .failed))
        let batch = DownloadEpisodeCatalog.nextBatch(in: catalog, records: records, count: 20, includeFillers: false)
        XCTAssertEqual(batch.count, 20)
        XCTAssertEqual(batch.first?.id, "53")
        XCTAssertEqual(batch.last?.id, "73")
        XCTAssertFalse(batch.contains { $0.isFiller || $0.id == "51" })
        XCTAssertEqual(DownloadEpisodeCatalog.nextBatch(in: catalog, records: records, count: 3, includeFillers: true).map(\.id), ["52", "53", "54"])
        XCTAssertTrue(DownloadEpisodeCatalog.nextBatch(in: catalog, records: [], count: 20, includeFillers: false).isEmpty)
        XCTAssertTrue(DownloadEpisodeCatalog.nextBatch(in: catalog, records: records, count: 0, includeFillers: false).isEmpty)
        let final = EpisodeDownload(anime: anime, episode: catalog[0], catalogPosition: 0, finalCanonEpisode: nil, status: .ready)
        XCTAssertTrue(DownloadEpisodeCatalog.nextBatch(in: catalog, records: records + [final], count: 20, includeFillers: true).isEmpty)
    }

    @MainActor
    func testDownloadCatalogPersistsOfflineAndIsRemovedWithItsSeries() throws {
        let suite = "AnimeBoxTests.downloadCatalog.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        let directory = URL.temporaryDirectory.appending(path: suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: directory) }
        let anime = Anime(id: "show", name: "Series")
        let other = Anime(id: "other", name: "Other")
        let first = Episode(id: "1", name: "Episode 1")
        let filler = Episode(id: "2", name: "Episode 2", filer: "1")
        let third = Episode(id: "3", name: "Episode 3")
        let oldExtra = Episode(id: "special", name: "Special")
        let records = [
            EpisodeDownload(anime: anime, episode: first, catalogPosition: 2, finalCanonEpisode: nil, status: .ready),
            EpisodeDownload(anime: anime, episode: third, catalogPosition: 0, finalCanonEpisode: nil, status: .ready),
            EpisodeDownload(anime: anime, episode: oldExtra, catalogPosition: 3, finalCanonEpisode: nil, status: .ready),
            EpisodeDownload(anime: other, episode: Episode(id: "other1", name: "Episode 1"), catalogPosition: 0, finalCanonEpisode: nil, status: .ready)
        ]
        defaults.set(try JSONEncoder().encode(Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0) })), forKey: "downloads.episodes")
        let downloads = EpisodeDownloads(api: .live, defaults: defaults, directory: directory)
        downloads.enqueue(anime: anime, catalog: [third, filler, first], selected: [first.id])
        downloads.rememberCatalog([records[3].episode], for: other.id)
        let restored = EpisodeDownloads(api: .live, defaults: defaults, directory: directory)
        XCTAssertEqual(restored.episodeCatalog(for: anime.id).map(\.id), ["3", "2", "1", "special"])
        XCTAssertTrue(restored.episodeCatalog(for: anime.id)[1].isFiller)
        XCTAssertEqual(restored.records.count, 4, "Missing placeholders must never become download records")
        try restored.removeAll(forAnimeID: anime.id)
        XCTAssertNil(restored.catalogs[anime.id])
        XCTAssertNotNil(restored.catalogs[other.id])
        XCTAssertNil(EpisodeDownloads(api: .live, defaults: defaults, directory: directory).catalogs[anime.id])
    }

    func testDownloadProgressHandlesUnknownTotalsAndOverruns() {
        let progress = Progress(totalUnitCount: 100)
        progress.completedUnitCount = 37
        XCTAssertEqual(EpisodeDownloads.fraction(for: progress), 0.37)
        progress.completedUnitCount = 120
        XCTAssertEqual(EpisodeDownloads.fraction(for: progress), 1)
        progress.totalUnitCount = 0
        XCTAssertNil(EpisodeDownloads.fraction(for: progress))
        progress.totalUnitCount = -1
        XCTAssertNil(EpisodeDownloads.fraction(for: progress))
    }

    @MainActor
    func testPlaybackKeepsDisplayAwakeAndRestoresIdleTimer() {
        let application = UIApplication.shared
        let original = application.isIdleTimerDisabled
        defer { application.isIdleTimerDisabled = original }
        let controller = PlaybackDisplaySleepController()

        application.isIdleTimerDisabled = false
        controller.update(isPlaybackActive: true, isAppActive: true)
        controller.update(isPlaybackActive: true, isAppActive: true)
        XCTAssertTrue(application.isIdleTimerDisabled)

        controller.update(isPlaybackActive: false, isAppActive: true)
        XCTAssertFalse(application.isIdleTimerDisabled, "Pausing or ending playback restores auto-lock")

        controller.update(isPlaybackActive: true, isAppActive: true)
        controller.update(isPlaybackActive: true, isAppActive: false)
        XCTAssertFalse(application.isIdleTimerDisabled, "Background playback allows display sleep")

        controller.update(isPlaybackActive: true, isAppActive: true)
        XCTAssertTrue(application.isIdleTimerDisabled, "Returning to active playback keeps the display awake")
        controller.update(isPlaybackActive: false, isAppActive: false)
        XCTAssertFalse(application.isIdleTimerDisabled)

        application.isIdleTimerDisabled = true
        controller.update(isPlaybackActive: true, isAppActive: true)
        controller.update(isPlaybackActive: false, isAppActive: false)
        XCTAssertTrue(application.isIdleTimerDisabled, "Preserve an existing keep-awake request")
    }

    func testDetailNavigationFollowsMeaningfulScrollDirection() {
        var visibility = ScrollAwareNavigationVisibility()

        visibility.update(offset: 0)
        visibility.update(offset: -5)
        XCTAssertTrue(visibility.isVisible, "Small scroll movement should not flicker the back button")

        visibility.update(offset: -20)
        XCTAssertFalse(visibility.isVisible)

        visibility.update(offset: -15)
        XCTAssertFalse(visibility.isVisible, "Small direction changes should not flicker the back button")
        visibility.update(offset: -8)
        XCTAssertTrue(visibility.isVisible, "Scrolling upward should restore navigation")

        visibility.update(offset: -30)
        XCTAssertFalse(visibility.isVisible)
        visibility.update(offset: -10)
        XCTAssertTrue(visibility.isVisible, "Navigation should always be visible near the top")
    }

    func testPlayerFullscreenGestureRequiresDeliberateVerticalSwipe() {
        XCTAssertEqual(
            PlayerFullscreenGesture.action(for: CGSize(width: 5, height: -90), isFullscreen: false),
            .enter
        )
        XCTAssertEqual(
            PlayerFullscreenGesture.action(for: CGSize(width: 5, height: 90), isFullscreen: true),
            .exit
        )
        XCTAssertNil(PlayerFullscreenGesture.action(for: CGSize(width: 0, height: 40), isFullscreen: false))
        XCTAssertNil(PlayerFullscreenGesture.action(for: CGSize(width: 90, height: -70), isFullscreen: false))
        XCTAssertNil(PlayerFullscreenGesture.action(for: CGSize(width: 0, height: 90), isFullscreen: false))
    }

    func testFullscreenPlayerGestureZonesReserveCenterForExit() {
        XCTAssertEqual(PlayerGestureZone.at(90, width: 900), .volume)
        XCTAssertEqual(PlayerGestureZone.at(450, width: 900), .center)
        XCTAssertEqual(PlayerGestureZone.at(810, width: 900), .brightness)
        XCTAssertFalse(PlayerGestureZone.allowsLevelAdjustment(in: CGSize(width: 393, height: 852)))
        XCTAssertTrue(PlayerGestureZone.allowsLevelAdjustment(in: CGSize(width: 852, height: 393)))
        XCTAssertFalse(PlayerFullscreenGesture.isVertical(CGSize(width: 80, height: 15)))
    }

    func testPlayNextWindowUsesTwoMinutesByDefaultAndAllowsAnOverride() {
        XCTAssertFalse(NextEpisodeTiming.isNearEnd(position: 1_379, duration: 1_500))
        XCTAssertTrue(NextEpisodeTiming.isNearEnd(position: 1_380, duration: 1_500))
        XCTAssertFalse(NextEpisodeTiming.isNearEnd(position: 1_409, duration: 1_500, leadTime: 90))
        XCTAssertTrue(NextEpisodeTiming.isNearEnd(position: 1_410, duration: 1_500, leadTime: 90))
        XCTAssertTrue(NextEpisodeTiming.isNearEnd(position: 180, duration: 480, leadTime: 300))
        XCTAssertFalse(NextEpisodeTiming.isNearEnd(position: 0, duration: 30))
        XCTAssertTrue(NextEpisodeTiming.isNearEnd(position: 20, duration: 30))
        XCTAssertFalse(NextEpisodeTiming.isNearEnd(position: 120, duration: .infinity))
        XCTAssertFalse(NextEpisodeTiming.isNearEnd(position: .nan, duration: 1_500))
    }

    @MainActor
    func testSQLiteBackupRoundTripAndRemovalTombstone() throws {
        let sourceDefaults = UserDefaults(suiteName: "AnimeBoxTests.source.\(UUID())")!
        let restoredDefaults = UserDefaults(suiteName: "AnimeBoxTests.restored.\(UUID())")!
        let source = LibraryStore(defaults: sourceDefaults)
        let anime = Anime(id: "42", name: "Cloud Story", year: "2026")
        let watchingAnime = Anime(id: "43", name: "Current Story", year: "2026")
        let episode = Episode(id: "4201", name: "Episode 1")
        source.toggleFavorite(anime)
        source.setCategory(.watchingNow, for: watchingAnime)
        source.toggleSeen(episode)
        let backup = try source.backupData()

        let restored = LibraryStore(defaults: restoredDefaults)
        try restored.mergeBackup(backup, catalog: [anime])
        XCTAssertTrue(restored.isFavorite(anime))
        XCTAssertEqual(restored.category(for: watchingAnime), .watchingNow)
        XCTAssertTrue(restored.isSeen(episode))

        restored.toggleFavorite(anime)
        restored.markUnseen(episode)
        try restored.mergeBackup(backup, catalog: [anime])
        XCTAssertFalse(restored.isFavorite(anime), "A cloud pull must not resurrect an explicit local removal")
        XCTAssertFalse(restored.isSeen(episode), "A cloud pull must not resurrect an episode marked unwatched")
    }

    @MainActor
    func testHalfwayPlaybackAutomaticallyStartsWatchingAndPersists() {
        let suite = "AnimeBoxTests.autoWatching.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = LibraryStore(defaults: defaults)
        let anime = Anime(id: "new-series", name: "New series", status: "Completed")
        let episode = Episode(id: "first", name: "Episode 1")
        let episodes = [Episode(id: "last", name: "Episode 2"), episode]
        var changes = 0
        store.onChange = { changes += 1 }
        store.recordPlayback(of: episode, anime: anime, episodes: episodes, position: 49, duration: 100)
        XCTAssertNil(store.category(for: anime))
        XCTAssertEqual(LibraryStore(defaults: defaults).recentlyPlayedAnime.map(\.id), [anime.id])
        store.recordPlayback(of: episode, anime: anime, episodes: episodes, position: 50, duration: 100)
        XCTAssertEqual(store.category(for: anime), .watchingNow)
        XCTAssertFalse(store.isSeen(episode))
        XCTAssertEqual(LibraryStore(defaults: defaults).category(for: anime), .watchingNow)
        XCTAssertEqual(store.favorites.map(\.id), [anime.id])
        store.recordPlayback(of: episode, anime: anime, episodes: episodes, position: 60, duration: 100)
        XCTAssertEqual(changes, 1, "Periodic playback must not repeatedly reschedule cloud sync")
    }

    @MainActor
    func testContinueWatchingResumesUnwatchedProgressOrPicksTheNextEpisode() {
        let suite = "AnimeBoxTests.continueWatching.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let library = LibraryStore(defaults: defaults)
        let progress = PlaybackProgressStore(defaults: defaults)
        let episodes = (1...4).reversed().map { Episode(id: "episode-\($0)", name: "Episode \($0)") }
        let (fourth, third, second, first) = (episodes[0], episodes[1], episodes[2], episodes[3])

        XCTAssertEqual(progress.episodeToContinue(in: episodes, library: library), first)
        library.markSeen(second)
        progress.save(episodeID: second.id, position: 10, duration: 100)
        XCTAssertEqual(progress.episodeToContinue(in: episodes, library: library), third)
        progress.save(episodeID: fourth.id, position: 20, duration: 100)
        XCTAssertEqual(progress.episodeToContinue(in: episodes, library: library), fourth)
        library.markSeen(third)
        library.markSeen(fourth)
        XCTAssertEqual(progress.episodeToContinue(in: episodes, library: library), first)
        library.markSeen(first)
        XCTAssertNil(progress.episodeToContinue(in: episodes, library: library))
    }

    @MainActor
    func testCompletingLastCanonEpisodeIgnoresTrailingFiller() {
        let suite = "AnimeBoxTests.autoCompleted.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = LibraryStore(defaults: defaults)
        let anime = Anime(id: "finished", name: "Finished series", status: "مكتمل")
        let filler = Episode(id: "filler", name: "Episode 3", filer: "1")
        let finale = Episode(id: "finale", name: "Episode 2")
        let first = Episode(id: "first", name: "Episode 1")
        let episodes = [filler, finale, first]
        store.setCategory(.watchLater, for: anime)
        store.completePlayback(of: first, anime: anime, episodes: episodes)
        XCTAssertEqual(store.category(for: anime), .watchingNow)
        store.recordPlayback(of: finale, anime: anime, episodes: episodes, position: 89, duration: 100)
        XCTAssertEqual(store.category(for: anime), .watchingNow)
        store.recordPlayback(of: finale, anime: anime, episodes: episodes, position: 90, duration: 100)
        XCTAssertEqual(store.category(for: anime), .watched)
        XCTAssertTrue(store.isSeen(finale))
        XCTAssertFalse(store.isSeen(filler))
        store.recordPlayback(of: first, anime: anime, episodes: episodes, position: 50, duration: 100)
        XCTAssertEqual(store.category(for: anime), .watched, "Rewatching must not undo completion")
        XCTAssertEqual(LibraryStore(defaults: defaults).category(for: anime), .watched)
    }

    @MainActor
    func testOngoingAndUnknownSeriesStayWatchingAfterLatestEpisode() {
        let suite = "AnimeBoxTests.ongoing.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = LibraryStore(defaults: defaults)
        for status in ["مستمر", "Ongoing", "", "Unknown"] {
            let anime = Anime(id: status, name: "Series", status: status)
            let latest = Episode(id: "latest-\(status)", name: "Episode 1")
            store.completePlayback(of: latest, anime: anime, episodes: [latest])
            XCTAssertEqual(store.category(for: anime), .watchingNow)
        }
        let anime = Anime(id: "all-filler", name: "Filler series", status: "Completed")
        let filler = Episode(id: "only-filler", name: "Episode 1", filer: "1")
        store.completePlayback(of: filler, anime: anime, episodes: [filler])
        XCTAssertEqual(store.category(for: anime), .watchingNow)
    }

    @MainActor
    func testInvalidPlaybackDoesNotChangeLibrary() {
        let suite = "AnimeBoxTests.invalidPlayback.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = LibraryStore(defaults: defaults)
        let anime = Anime(id: "invalid", name: "Series", status: "Completed")
        let episode = Episode(id: "invalid-episode", name: "Episode 1")
        for (position, duration) in [(Double.nan, 100.0), (100, Double.infinity), (100, 0), (-50, 100)] {
            store.recordPlayback(of: episode, anime: anime, episodes: [episode], position: position, duration: duration)
        }
        XCTAssertNil(store.category(for: anime))
        XCTAssertFalse(store.isSeen(episode))
    }

    func testAnime4KOffersOffAndEveryBundledPreset() {
        XCTAssertEqual(Anime4KPlaybackMode.allCases.count, 13)
        XCTAssertEqual(Anime4KPlaybackMode.fastModes.count, 6)
        XCTAssertEqual(Anime4KPlaybackMode.highQualityModes.count, 6)
        XCTAssertEqual(Anime4KPlaybackMode.benchmarkPriority.count, 12)
        XCTAssertNil(Anime4KPlaybackMode.off.preset)
        XCTAssertTrue(Anime4KPlaybackMode.allCases.dropFirst().allSatisfy { $0.preset != nil })
    }

    func testAnime4KBenchmarkRecommendsHighestPrioritySmoothMode() {
        let samples = [
            Anime4KBenchmarkSample(
                mode: .modeAAHQ,
                averageMilliseconds: 45,
                worstMilliseconds: 52,
                errorDescription: nil
            ),
            Anime4KBenchmarkSample(
                mode: .modeAHQ,
                averageMilliseconds: 22,
                worstMilliseconds: 27,
                errorDescription: nil
            ),
            Anime4KBenchmarkSample(
                mode: .modeAFast,
                averageMilliseconds: 8,
                worstMilliseconds: 10,
                errorDescription: nil
            )
        ]

        XCTAssertEqual(
            Anime4KBenchmarkReport.recommendation(from: samples),
            .modeAHQ
        )
    }

    func testAnime4KBenchmarkFallsBackToOffWithoutSmoothPreset() {
        let samples = [
            Anime4KBenchmarkSample(
                mode: .modeAFast,
                averageMilliseconds: 31,
                worstMilliseconds: 40,
                errorDescription: nil
            )
        ]

        XCTAssertEqual(
            Anime4KBenchmarkReport.recommendation(from: samples),
            .off
        )
    }

    func testAnimeSubtitle() {
        let anime = Anime(id: "1", name: "Cloud", status: "Ongoing", year: "2026")
        XCTAssertEqual(anime.subtitle, "2026 • Ongoing")
    }

    func testEpisodeNumberSupportsLatinAndArabicDigits() {
        XCTAssertEqual(Episode(id: "1", name: "Episode 1170").episodeNumber, 1170)
        XCTAssertEqual(Episode(id: "2", name: "الحلقة ١٢").episodeNumber, 12)
        XCTAssertNil(Episode(id: "3", name: "Special").episodeNumber)
    }

    @MainActor
    func testWatchedEpisodeProgressIsAssociatedWithAnime() {
        let suiteName = "AnimeBoxTests.aniListProgress.\(UUID())"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = LibraryStore(defaults: defaults)
        let anime = Anime(id: "cloud", name: "Cloud Story")

        store.markSeen(Episode(id: "ep-2", name: "Episode 2"), anime: anime)
        store.markSeen(Episode(id: "ep-5", name: "Episode 5"), anime: anime)
        XCTAssertEqual(store.highestWatchedEpisode(forAnimeID: anime.id), 5)

        let restored = LibraryStore(defaults: defaults)
        XCTAssertEqual(restored.highestWatchedEpisode(forAnimeID: anime.id), 5)
    }

    func testAniListStatusAndConservativeTitleNormalization() {
        XCTAssertEqual(AniListStatus.current.libraryCategory, .watchingNow)
        XCTAssertEqual(AniListStatus.planning.libraryCategory, .watchLater)
        XCTAssertEqual(AniListStatus.completed.libraryCategory, .watched)
        XCTAssertEqual(AniListStatus.dropped.libraryCategory, .dropped)
        XCTAssertEqual(AniListSyncManager.normalizedTitle("Frieren: Beyond Journey’s End"), "frierenbeyondjourneysend")
    }

    func testNextEpisodeUsesNewestFirstServerOrder() {
        let episodes = [
            Episode(id: "3", name: "Episode 3"),
            Episode(id: "2", name: "Episode 2"),
            Episode(id: "1", name: "Episode 1")
        ]
        XCTAssertEqual(episodes.nextEpisode(after: episodes[2])?.id, "2")
        XCTAssertEqual(episodes.nextEpisode(after: episodes[1])?.id, "3")
        XCTAssertNil(episodes.nextEpisode(after: episodes[0]))
    }

    func testNextEpisodeSkipsConsecutiveFillersAndCanOverride() {
        let episodes = [
            Episode(id: "5", name: "Episode 5"),
            Episode(id: "4", name: "Episode 4", filer: "1"),
            Episode(id: "3", name: "Episode 3", filer: "1"),
            Episode(id: "2", name: "Episode 2"),
            Episode(id: "1", name: "Episode 1")
        ]
        XCTAssertEqual(episodes.nextEpisode(after: episodes[4], skippingFillers: true)?.id, "2")
        XCTAssertEqual(episodes.nextEpisode(after: episodes[3], skippingFillers: true)?.id, "5")
        XCTAssertEqual(episodes.nextEpisode(after: episodes[3])?.id, "3")
        XCTAssertEqual(episodes.nextEpisode(after: episodes[2], skippingFillers: true)?.id, "5")
        XCTAssertNil(episodes.nextEpisode(after: episodes[0], skippingFillers: true))
        XCTAssertNil(episodes.nextEpisode(after: Episode(id: "missing", name: "Episode 0"), skippingFillers: true))
    }

    func testNextEpisodeWithOnlyFillerRemainingAndOfflineGaps() {
        let filler = Episode(id: "4", name: "Episode 4", filer: "1")
        let current = Episode(id: "1", name: "Episode 1")
        let offline = [filler, current]
        XCTAssertEqual(offline.nextEpisode(after: current, skippingFillers: true)?.id, filler.id)
        XCTAssertEqual(offline.nextEpisode(after: current)?.id, filler.id)
        let laterCanon = Episode(id: "8", name: "Episode 8")
        XCTAssertEqual([laterCanon, filler, current].nextEpisode(after: current, skippingFillers: true)?.id, laterCanon.id)
        XCTAssertNil([Episode]().nextEpisode(after: current, skippingFillers: true))
    }

    func testSkippingFillersFallsBackToImmediateNextWhenOnlyFillersRemain() {
        let current = Episode(id: "1", name: "Episode 1")
        let immediate = Episode(id: "2", name: "Episode 2", filer: "1")
        let last = Episode(id: "3", name: "Episode 3", filer: "1")
        let episodes = [last, immediate, current]
        XCTAssertEqual(episodes.nextEpisode(after: current, skippingFillers: true)?.id, immediate.id)
        XCTAssertEqual(episodes.nextEpisode(after: current)?.id, immediate.id)
        XCTAssertEqual(episodes.nextEpisode(after: immediate, skippingFillers: true)?.id, last.id)
        XCTAssertNil(episodes.nextEpisode(after: last, skippingFillers: true))
    }

    @MainActor
    func testFullscreenOrientationLockSurvivesPlayerTransitionsAndReleasesBothAxes() {
        defer { PlaybackOrientation.isFullscreen = false }
        let delegate = DownloadAppDelegate()
        PlaybackOrientation.isFullscreen = true
        let locked = delegate.application(UIApplication.shared, supportedInterfaceOrientationsFor: nil)
        XCTAssertTrue(locked.contains(.landscapeLeft))
        XCTAssertTrue(locked.contains(.landscapeRight))
        XCTAssertFalse(locked.contains(.portrait))
        PlaybackOrientation.isFullscreen = false
        let released = delegate.application(UIApplication.shared, supportedInterfaceOrientationsFor: nil)
        XCTAssertTrue(released.contains(.portrait))
        XCTAssertTrue(released.contains(.landscapeLeft), "Exiting fullscreen must not force a horizontal stand into portrait")
    }

    @MainActor
    func testEpisodeAdvanceShortTapFiresExactlyOnce() {
        let control = EpisodeAdvanceControl(holdDuration: 0.65)
        var events: [String] = []
        control.onTap = { events.append("tap") }
        control.onHold = { events.append("hold") }
        control.onPressChanged = { events.append($0 ? "down" : "up") }
        control.sendActions(for: .touchDown)
        control.sendActions(for: .touchUpInside)
        control.sendActions(for: .touchUpInside)
        XCTAssertEqual(events, ["down", "up", "tap"])
    }

    @MainActor
    func testEpisodeAdvanceHoldDoesNotAlsoTapOnRelease() async {
        let control = EpisodeAdvanceControl(holdDuration: 0.01)
        let held = expectation(description: "Hold recognized")
        var taps = 0
        var holds = 0
        control.onTap = { taps += 1 }
        control.onHold = { holds += 1; held.fulfill() }
        control.sendActions(for: .touchDown)
        await fulfillment(of: [held], timeout: 1)
        control.sendActions(for: .touchUpInside)
        XCTAssertEqual(holds, 1)
        XCTAssertEqual(taps, 0)
    }

    @MainActor
    func testEpisodeAdvanceDragCancellationFiresNeitherAction() async {
        let control = EpisodeAdvanceControl(holdDuration: 0.01)
        let action = expectation(description: "Cancelled press has no action")
        action.isInverted = true
        control.onTap = { action.fulfill() }
        control.onHold = { action.fulfill() }
        control.sendActions(for: .touchDown)
        control.sendActions(for: .touchDragExit)
        control.sendActions(for: .touchUpInside)
        await fulfillment(of: [action], timeout: 0.05)
    }

    private func catalogCacheFixture() -> (URLSession, URLCache) {
        CatalogCacheFixtureProtocol.requests = 0
        CatalogCacheFixtureProtocol.status = 200
        CatalogCacheFixtureProtocol.failure = nil
        CatalogCacheFixtureProtocol.delay = 0
        CatalogCacheFixtureProtocol.body = CatalogCacheFixtureProtocol.catalogBody
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.protocolClasses = [CatalogCacheFixtureProtocol.self]
        return (URLSession(configuration: configuration), URLCache(memoryCapacity: 1_024 * 1_024, diskCapacity: 0, diskPath: nil))
    }

    func testWatchOrderKeepsResearchedOrderAndMatchesAliasesWithoutSortingByYear() throws {
        let anchor = Anime(id: "second", name: "Sky Chronicle II", year: "2017")
        let first = Anime(id: "first", name: "Sky Chronicle", year: "2019")
        let plan = try GeminiWatchOrderService.parse(watchResearchFixture(), anime: anchor, mode: .firstWatch, catalog: [anchor, first])
        XCTAssertEqual(plan.steps.map(\.anime?.id), ["first", "second"])
        XCTAssertEqual(plan.sources.first?.url.absoluteString, "https://example.com/viewing-guide")
        XCTAssertFalse(plan.searchSuggestions.isEmpty)
        XCTAssertEqual(plan.mode, .firstWatch)
    }

    func testWatchOrderRejectsUngroundedAndIncompleteAnswers() throws {
        let anchor = Anime(id: "second", name: "Sky Chronicle II", year: "2017")
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: watchResearchFixture()) as? [String: Any])
        object["candidates"] = [["finishReason": "STOP", "content": ["parts": [["text": "{}"]]]]]
        XCTAssertThrowsError(try GeminiWatchOrderService.parse(JSONSerialization.data(withJSONObject: object), anime: anchor, mode: .firstWatch, catalog: [anchor]))
        object = try XCTUnwrap(JSONSerialization.jsonObject(with: watchResearchFixture()) as? [String: Any])
        var candidates = try XCTUnwrap(object["candidates"] as? [[String: Any]])
        candidates[0]["finishReason"] = "MAX_TOKENS"
        object["candidates"] = candidates
        XCTAssertThrowsError(try GeminiWatchOrderService.parse(JSONSerialization.data(withJSONObject: object), anime: anchor, mode: .firstWatch, catalog: [anchor]))
    }

    func testWatchOrderRejectsDuplicatePartsAndUnsafeSources() throws {
        let anchor = Anime(id: "second", name: "Sky Chronicle II", year: "2017")
        XCTAssertThrowsError(try GeminiWatchOrderService.parse(watchResearchFixture(duplicate: true), anime: anchor, mode: .firstWatch, catalog: [anchor]))
        XCTAssertThrowsError(try GeminiWatchOrderService.parse(watchResearchFixture(sourceURL: "javascript:alert(1)"), anime: anchor, mode: .firstWatch, catalog: [anchor]))
        XCTAssertFalse(WatchSource.isWebURL(URL(string: "file:///etc/passwd")!))
        XCTAssertFalse(WatchSource.isWebURL(URL(string: "https://user:secret@example.com")!))
        XCTAssertThrowsError(try GeminiWatchOrderService.parse(watchResearchFixture(), anime: Anime(id: "wrong", name: "Another franchise"), mode: .firstWatch, catalog: []))
    }

    func testWatchOrderRequiresSourcesFromResearchRatherThanFormatting() throws {
        let anchor = Anime(id: "second", name: "Sky Chronicle II", year: "2017")
        let formatted = try watchResearchFixture()
        let ungrounded = Data(#"{"candidates":[{"finishReason":"STOP","content":{"parts":[{"text":"Unverified research"}]}}]}"#.utf8)
        XCTAssertThrowsError(try GeminiWatchOrderService.parse(formatted, groundingData: ungrounded, anime: anchor, mode: .releaseOrder, catalog: [anchor]))
        let plan = try GeminiWatchOrderService.parse(formatted, groundingData: formatted, anime: anchor, mode: .releaseOrder, catalog: [anchor])
        XCTAssertEqual(plan.mode, .releaseOrder)
        XCTAssertEqual(WatchOrderMode.releaseOrder.title, "Release order")
        XCTAssertTrue(WatchOrderMode.releaseOrder.instruction.contains("original premiere"))
    }

    func testWatchTitleMatchingKeepsAmbiguousOrDifferentAdaptationsUnmatched() {
        let step = WatchPlanStep(title: "Cloud Story", aliases: ["قصة الغيمة"], year: 2020, format: "TV", isOptional: false, reason: "Start here")
        let original = Anime(id: "original", name: "Cloud Story", year: "2020")
        let remake = Anime(id: "remake", name: "Cloud Story", year: "2025")
        XCTAssertEqual(step.matched(in: [original, remake])?.id, original.id)
        XCTAssertNil(step.matched(in: [remake]))
        XCTAssertNil(step.matched(in: [original, Anime(id: "duplicate", name: "Cloud Story", year: "2020")]))
        XCTAssertEqual(step.matched(in: [Anime(id: "arabic", name: "قصة الغيمة", year: "2020")])?.id, "arabic")
    }

    @MainActor
    func testGeminiEnvironmentKeyRejectsEmptyAndMalformedValues() {
        XCTAssertNil(GeminiSettings.environmentKey([:]))
        XCTAssertNil(GeminiSettings.environmentKey(["GEMINI_API_KEY": "  "]))
        XCTAssertNil(GeminiSettings.environmentKey(["GEMINI_API_KEY": "invalid key"]))
        XCTAssertEqual(GeminiSettings.environmentKey(["GEMINI_API_KEY": " fixture-key\n"]), "fixture-key")
    }

    func testGeminiResearchRequestUsesFreeTierSearchAndValidatedJSONWithoutLeakingKeyIntoPrompt() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [WatchResearchFixtureProtocol.self]
        WatchResearchFixtureProtocol.responseBody = try guidedWatchResearchFixture()
        WatchResearchFixtureProtocol.status = 200
        WatchResearchFixtureProtocol.requestBodies = []
        let service = GeminiWatchOrderService(session: URLSession(configuration: configuration))
        let anchor = Anime(id: "second", name: "Sky Chronicle II", year: "2017")
        let plan = try await service.research(anime: anchor, related: [], mode: .chronological, catalog: [anchor], episodeCatalog: guidedInventory(), apiKey: "fixture-only-not-a-real-key")
        XCTAssertEqual(plan.mode, .chronological)
        let request = try XCTUnwrap(WatchResearchFixtureProtocol.requestBody)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: request) as? [String: Any])
        XCTAssertEqual(WatchResearchFixtureProtocol.url?.lastPathComponent, GeminiWatchOrderService.model + ":generateContent")
        XCTAssertEqual(WatchResearchFixtureProtocol.requestBodies.count, 2)
        let research = try XCTUnwrap(WatchResearchFixtureProtocol.requestBodies.first)
        let researchJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: research) as? [String: Any])
        XCTAssertNotNil((researchJSON["tools"] as? [[String: Any]])?.first?["google_search"])
        XCTAssertNil((researchJSON["generationConfig"] as? [String: Any])?["responseMimeType"])
        XCTAssertTrue(String(decoding: research, as: UTF8.self).contains("OVA: The bridge"))
        XCTAssertTrue(String(decoding: request, as: UTF8.self).contains("ep1"))
        XCTAssertNil(json["tools"])
        XCTAssertEqual((json["generationConfig"] as? [String: Any])?["responseMimeType"] as? String, "application/json")
        XCTAssertNotNil((json["generationConfig"] as? [String: Any])?["responseJsonSchema"])
        XCTAssertFalse(String(decoding: request, as: UTF8.self).contains("fixture-only-not-a-real-key"))
        XCTAssertTrue(WatchResearchFixtureProtocol.keyHeaderWasPresent)
        XCTAssertNil(WatchResearchFixtureProtocol.url?.query)
    }

    func testGeminiResearchSurfacesQuotaInsteadOfInventingAPlan() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [WatchResearchFixtureProtocol.self]
        WatchResearchFixtureProtocol.status = 429
        WatchResearchFixtureProtocol.responseBody = Data()
        defer { WatchResearchFixtureProtocol.status = 200 }
        let service = GeminiWatchOrderService(session: URLSession(configuration: configuration))
        do {
            _ = try await service.research(anime: guidedInventory()[0].anime, related: [], mode: .firstWatch, catalog: [], episodeCatalog: guidedInventory(), apiKey: "fixture-only-not-a-real-key")
            XCTFail("Quota failure must not produce an invented local order")
        } catch let error as WatchOrderError {
            guard case .quota = error else { return XCTFail("Expected quota error") }
        }
    }

    @MainActor
    func testWatchPlanPersistenceAndProgressKeepMissingRequiredPartsInSequence() throws {
        let suiteName = "AnimeBoxTests.watchPlan.\(UUID())"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let library = LibraryStore(defaults: defaults)
        let store = WatchPlanStore(defaults: defaults)
        let anchor = Anime(id: "second", name: "Sky Chronicle II", year: "2017")
        let first = Anime(id: "first", name: "Sky Chronicle", year: "2019")
        var plan = try GeminiWatchOrderService.parse(watchResearchFixture(), anime: anchor, mode: .firstWatch, catalog: [anchor, first])
        plan.steps.insert(WatchPlanStep(title: "Required film", aliases: [], year: 2018, format: "Movie", isOptional: false, reason: "Required story between parts"), at: 1)
        try store.save(plan)
        library.setCategory(.watched, for: first)
        XCTAssertEqual(store.nextStep(in: plan, library: library)?.title, "Required film", "Do not skip a missing required upload")
        let restored = WatchPlanStore(defaults: defaults)
        XCTAssertEqual(restored.plans.first?.steps.count, 3)
        XCTAssertEqual(restored.plans.first?.sources, plan.sources)
        try restored.update(plan.id) { $0.steps[1].completionOverride = true }
        XCTAssertEqual(restored.nextStep(in: restored.plans[0], library: library)?.anime?.id, anchor.id)
        XCTAssertNil(library.category(for: anchor), "Plan-only completion must not rewrite the library")
    }

    @MainActor
    func testWatchPlanOptionalPartsAndManualRewatchOverride() throws {
        let suiteName = "AnimeBoxTests.optionalPlan.\(UUID())"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let library = LibraryStore(defaults: defaults)
        let store = WatchPlanStore(defaults: defaults)
        let anchor = Anime(id: "second", name: "Sky Chronicle II", year: "2017")
        var plan = try GeminiWatchOrderService.parse(watchResearchFixture(), anime: anchor, mode: .firstWatch, catalog: [anchor])
        plan.steps.insert(WatchPlanStep(title: "Side story", aliases: [], year: 2016, format: "OVA", isOptional: true, reason: "Optional"), at: 0)
        XCTAssertEqual(store.nextStep(in: plan, library: library)?.title, "Sky Chronicle")
        plan.includeOptional = true
        XCTAssertEqual(store.nextStep(in: plan, library: library)?.title, "Side story")
        library.setCategory(.watched, for: anchor)
        XCTAssertTrue(store.isComplete(plan.steps[2], library: library))
        plan.steps[2].completionOverride = false
        XCTAssertFalse(store.isComplete(plan.steps[2], library: library), "Explicit rewatch overrides past library completion")
    }

    @MainActor
    func testUpdatingResearchedPlanPreservesProgressAndEncodingFailureKeepsSavedData() throws {
        let suiteName = "AnimeBoxTests.updatePlan.\(UUID())"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = WatchPlanStore(defaults: defaults)
        let anchor = Anime(id: "second", name: "Sky Chronicle II", year: "2017")
        var plan = try GeminiWatchOrderService.parse(watchResearchFixture(), anime: anchor, mode: .firstWatch, catalog: [anchor])
        plan.steps[0].completionOverride = true
        try store.save(plan)
        let regenerated = try GeminiWatchOrderService.parse(watchResearchFixture(), anime: anchor, mode: .firstWatch, catalog: [anchor])
        try store.save(regenerated)
        XCTAssertEqual(store.plans[0].steps[0].completionOverride, true)
        let invalid = WatchPlan(anchor: anchor, mode: .firstWatch, guide: "Invalid timestamp", cautions: [], steps: [], sources: [], searchSuggestions: "", researchedAt: Date(timeIntervalSince1970: .infinity))
        XCTAssertThrowsError(try store.save(invalid))
        XCTAssertEqual(store.plans.count, 1)
        XCTAssertEqual(store.plans[0].steps.count, 2)
    }

    private func guidedInventory() -> [WatchPlannerEntry] {
        let anime = Anime(id: "second", name: "Sky Chronicle II", year: "2017")
        return [WatchPlannerEntry(anime: anime, episodes: [
            Episode(id: "ep1", name: "Episode 1"), Episode(id: "ep2", name: "Episode 2"),
            Episode(id: "ova", name: "OVA: The bridge"), Episode(id: "ep3", name: "Episode 3"), Episode(id: "ep4", name: "Episode 4")
        ])]
    }

    private func guidedWatchResearchFixture(segments: [[String: Any]]? = nil) throws -> Data {
        let segments = segments ?? [
            ["anime_id": "second", "start_episode_id": "ep1", "end_episode_id": "ep2", "optional": false, "reason": "Begin here"],
            ["anime_id": "second", "start_episode_id": "ova", "end_episode_id": "ova", "optional": true, "reason": "Optional side story"],
            ["anime_id": "second", "start_episode_id": "ep3", "end_episode_id": "ep4", "optional": false, "reason": "Return to the main story"]
        ]
        let payload: [String: Any] = ["summary": "Your guided route", "cautions": [], "segments": segments]
        var response = try XCTUnwrap(JSONSerialization.jsonObject(with: watchResearchFixture()) as? [String: Any])
        var candidates = try XCTUnwrap(response["candidates"] as? [[String: Any]])
        candidates[0]["content"] = ["parts": [["text": String(decoding: try JSONSerialization.data(withJSONObject: payload), as: UTF8.self)]]]
        response["candidates"] = candidates
        return try JSONSerialization.data(withJSONObject: response)
    }

    func testGuidedPlanUsesActualEpisodeIDsAndReturnsToTheSameUpload() throws {
        let inventory = guidedInventory()
        let anchor = inventory[0].anime
        let plan = try GeminiWatchOrderService.parse(guidedWatchResearchFixture(), anime: anchor, mode: .chronological,
            catalog: [anchor], episodeCatalog: inventory)
        XCTAssertTrue(plan.isGuided)
        XCTAssertEqual(plan.steps.map { $0.episodes!.map(\.id) }, [["ep1", "ep2"], ["ova"], ["ep3", "ep4"]])
        XCTAssertEqual(plan.steps.map(\.anime?.id), ["second", "second", "second"])
        XCTAssertEqual(Set(plan.steps.map(\.id)).count, 3)
        XCTAssertEqual(plan.steps[0].episodeInstruction, "Episodes 1–2")
        XCTAssertEqual(plan.steps[1].episodeInstruction, "OVA: The bridge")
        let restored = try JSONDecoder().decode(WatchPlan.self, from: JSONEncoder().encode(plan))
        XCTAssertEqual(restored, plan)
    }

    func testGuidedPlaybackQueueStopsBeforeTheNextSpecial() throws {
        let inventory = guidedInventory()
        let anime = inventory[0].anime
        let plan = try GeminiWatchOrderService.parse(guidedWatchResearchFixture(), anime: anime, mode: .chronological,
            catalog: [anime], episodeCatalog: inventory)
        let rangeQueue = Array(plan.steps[0].episodes!.reversed())
        XCTAssertEqual(rangeQueue.nextEpisode(after: inventory[0].episodes[0])?.id, "ep2")
        XCTAssertNil(rangeQueue.nextEpisode(after: inventory[0].episodes[1]))
        XCTAssertEqual(Array(inventory[0].episodes.reversed()).nextEpisode(after: inventory[0].episodes[1])?.id, "ova")
    }

    func testGuidedPlanRejectsInventedReversedAndOverlappingEpisodes() throws {
        let inventory = guidedInventory()
        let anchor = inventory[0].anime
        for (animeID, start, end) in [("invented", "ep1", "ep2"), ("second", "fake", "ep2"), ("second", "ep4", "ep1")] {
            let segment: [String: Any] = ["anime_id": animeID, "start_episode_id": start, "end_episode_id": end, "optional": false, "reason": "Invalid"]
            XCTAssertThrowsError(try GeminiWatchOrderService.parse(guidedWatchResearchFixture(segments: [segment]), anime: anchor,
                mode: .chronological, catalog: [anchor], episodeCatalog: inventory))
        }
        let overlap: [[String: Any]] = [
            ["anime_id": "second", "start_episode_id": "ep1", "end_episode_id": "ep3", "optional": false, "reason": "First"],
            ["anime_id": "second", "start_episode_id": "ep2", "end_episode_id": "ep4", "optional": false, "reason": "Overlaps"]
        ]
        XCTAssertThrowsError(try GeminiWatchOrderService.parse(guidedWatchResearchFixture(segments: overlap), anime: anchor,
            mode: .chronological, catalog: [anchor], episodeCatalog: inventory))
    }

    @MainActor
    func testGuidedProgressCompletesEachRangeIndependentlyAndSkipsExtras() throws {
        let suite = "AnimeBoxTests.guided.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let library = LibraryStore(defaults: defaults)
        let store = WatchPlanStore(defaults: defaults)
        let inventory = guidedInventory()
        let anchor = inventory[0].anime
        var plan = try GeminiWatchOrderService.parse(guidedWatchResearchFixture(), anime: anchor, mode: .chronological,
            catalog: [anchor], episodeCatalog: inventory)
        library.setCategory(.watched, for: anchor)
        XCTAssertFalse(store.isComplete(plan.steps[0], library: library), "Whole-title categories cannot complete episode ranges")
        library.markSeen(inventory[0].episodes[0], anime: anchor)
        XCTAssertFalse(store.isComplete(plan.steps[0], library: library))
        library.markSeen(inventory[0].episodes[1], anime: anchor)
        XCTAssertTrue(store.isComplete(plan.steps[0], library: library))
        XCTAssertEqual(store.nextStep(in: plan, library: library)?.id, plan.steps[2].id)
        plan.includeOptional = true
        XCTAssertEqual(store.nextStep(in: plan, library: library)?.id, plan.steps[1].id)
        library.markSeen(inventory[0].episodes[2], anime: anchor)
        XCTAssertEqual(store.nextStep(in: plan, library: library)?.id, plan.steps[2].id)
        try store.save(plan)
        XCTAssertEqual(WatchPlanStore(defaults: defaults).plans.first?.steps[2].episodes?.map(\.id), ["ep3", "ep4"])
        plan.steps[0].completionOverride = true
        try store.save(plan)
        plan.steps[0].completionOverride = nil
        plan.steps[0].episodes?.insert(Episode(id: "added", name: "Newly uploaded special"), at: 1)
        try store.save(plan)
        XCTAssertNil(store.plans[0].steps[0].completionOverride, "New episode membership must not inherit a whole-range completion override")
    }

    private func watchResearchFixture(duplicate: Bool = false, sourceURL: String = "https://example.com/viewing-guide") throws -> Data {
        let first: [String: Any] = ["title": "Sky Chronicle", "aliases": [], "year": 2019, "format": "TV", "optional": false, "reason": "Start with the recommended introduction"]
        let second: [String: Any] = ["title": "Sky Chronicle II", "aliases": [], "year": 2017, "format": "TV", "optional": false, "reason": "Watch after the introduction despite the release dates"]
        let payload: [String: Any] = ["guide": "1. Sky Chronicle\n2. Sky Chronicle II", "cautions": ["Fixture guidance, not a live researched order"], "parts": duplicate ? [second, second] : [first, second]]
        let text = String(decoding: try JSONSerialization.data(withJSONObject: payload), as: UTF8.self)
        return try JSONSerialization.data(withJSONObject: ["candidates": [[
            "finishReason": "STOP", "content": ["parts": [["text": text]]],
            "groundingMetadata": [
                "webSearchQueries": ["viewing order"],
                "searchEntryPoint": ["renderedContent": "<a href='https://www.google.com/search?q=viewing+order'>Search</a>"],
                "groundingChunks": [["web": ["title": "Viewing guide", "uri": sourceURL]]]
            ]
        ]]])
    }

    func testGeminiQuotaDistinguishesUnavailableDailyAndTemporaryLimits() throws {
        let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/interactions")!
        let response = HTTPURLResponse(url: url, statusCode: 429, httpVersion: nil, headerFields: nil)!
        let zero = Data(#"{"error":{"message":"Quota exceeded","details":[{"violations":[{"quotaValue":"0"}]}]}}"#.utf8)
        guard case .quotaUnavailable = GeminiWatchOrderService.quotaError(zero, response: response) else { return XCTFail("Zero quota is not a temporary rate limit") }
        let daily = Data(#"{"error":{"details":[{"violations":[{"quotaId":"GenerateRequestsPerDayPerProjectPerModel-FreeTier","quotaValue":"20"}]},{"retryDelay":"2s"}]}}"#.utf8)
        guard case .dailyQuota = GeminiWatchOrderService.quotaError(daily, response: response) else { return XCTFail("A daily cap must not suggest a two-second retry") }
        let temporary = Data(#"{"error":{"details":[{"retryDelay":"12.4s"}]}}"#.utf8)
        guard case .rateLimited(let seconds) = GeminiWatchOrderService.quotaError(temporary, response: response) else { return XCTFail("Expected a retry delay") }
        XCTAssertEqual(seconds, 13)
    }

    func testGeminiQuotaHandlesMissingDetailsAndUntrustedRetryDelays() {
        let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/interactions")!
        let response = HTTPURLResponse(url: url, statusCode: 429, httpVersion: nil, headerFields: ["Retry-After": "10"])!
        guard case .rateLimited(let seconds) = GeminiWatchOrderService.quotaError(Data(), response: response) else { return XCTFail("Retry-After should work without a response body") }
        XCTAssertEqual(seconds, 10)
        let fallback = HTTPURLResponse(url: url, statusCode: 429, httpVersion: nil, headerFields: ["Retry-After": "inf"])!
        guard case .quota = GeminiWatchOrderService.quotaError(Data(), response: fallback) else { return XCTFail("Invalid delays should use the generic diagnostic") }
        let zeroMessage = Data(#"{"error":{"message":"Quota exceeded for metric, limit: 0, model: gemini-3.8-flash"}}"#.utf8)
        guard case .quotaUnavailable = GeminiWatchOrderService.quotaError(zeroMessage, response: fallback) else { return XCTFail("Zero-limit messages should explain missing quota") }
    }

    @MainActor
    func testExportOrganizesEpisodesAndPreservesOriginals() async throws {
        let suite = "AnimeBoxTests.export.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        let directory = URL.temporaryDirectory.appending(path: suite)
        let output = directory.appending(path: "export")
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let anime = Anime(id: "anime", name: "Series/Name")
        let records = [
            EpisodeDownload(anime: anime, episode: Episode(id: "1", name: "Episode 1"), catalogPosition: 0,
                            finalCanonEpisode: nil, status: .ready, relativePath: "1.mp4"),
            EpisodeDownload(anime: anime, episode: Episode(id: "2", name: "Episode 1"), catalogPosition: 1,
                            finalCanonEpisode: nil, status: .ready, relativePath: "2.mp4"),
            EpisodeDownload(anime: Anime(id: "other", name: "Series/Name"), episode: Episode(id: "3", name: "Episode 2"),
                            catalogPosition: 0, finalCanonEpisode: nil, status: .ready, relativePath: "3.mov")
        ]
        for record in records {
            try Data(record.id.utf8).write(to: directory.appending(path: record.relativePath!))
        }
        defaults.set(try JSONEncoder().encode(Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0) })),
                     forKey: "downloads.episodes")
        let downloads = EpisodeDownloads(api: .live, defaults: defaults, directory: directory)
        let folder = try await downloads.exportVideos(records.map(\.id), to: output)
        for (path, expected) in [
            ("Series-Name/Series-Name - Episode 1.mp4", "1"),
            ("Series-Name/Series-Name - Episode 1 (2).mp4", "2"),
            ("Series-Name (2)/Series-Name - Episode 2.mov", "3")
        ] {
            XCTAssertEqual(try Data(contentsOf: folder.appending(path: path)), Data(expected.utf8))
        }
        for record in records {
            XCTAssertNotNil(downloads.localURL(for: record.id))
        }
        XCTAssertEqual(downloads.records.count, 3)
        try downloads.remove("1")
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appending(path: "Series-Name/Series-Name - Episode 1.mp4").path))
    }

    @MainActor
    func testExportRejectsMissingDownloadsAndCleansFailedBatch() async throws {
        let suite = "AnimeBoxTests.exportFailure.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        let directory = URL.temporaryDirectory.appending(path: suite)
        let output = directory.appending(path: "export")
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let record = EpisodeDownload(anime: Anime(id: "anime", name: "Series"),
                                     episode: Episode(id: "hls", name: "Episode 1"), catalogPosition: 0,
                                     finalCanonEpisode: nil, status: .ready, relativePath: suite + ".movpkg", isHLS: true)
        // An invalid local package exercises the conversion failure without a network dependency.
        let package = URL.homeDirectory.appending(path: suite + ".movpkg")
        try Data([0]).write(to: package)
        defer { try? FileManager.default.removeItem(at: package) }
        defaults.set(try JSONEncoder().encode([record.id: record]), forKey: "downloads.episodes")
        let downloads = EpisodeDownloads(api: .live, defaults: defaults, directory: directory)
        do {
            _ = try await downloads.exportVideos(["missing"], to: output)
            XCTFail("Missing episodes must not be exported")
        } catch { XCTAssertTrue(error is DownloadError) }
        do {
            _ = try await downloads.exportVideos([record.id], to: output)
            XCTFail("An unsupported package must not be exported as a video")
        } catch {
            XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
            XCTAssertNotNil(downloads.localURL(for: record.id))
        }
    }

    @MainActor
    func testRemovingRestoredDownloadKeepsResumeAndWatchedState() throws {
        let suite = "AnimeBoxTests.downloads.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        let directory = FileManager.default.temporaryDirectory.appending(path: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let anime = Anime(id: "anime", name: "Series")
        let episode = Episode(id: "episode", name: "Episode 2")
        let record = EpisodeDownload(anime: anime, episode: episode, catalogPosition: 2,
                                     finalCanonEpisode: nil, status: .ready, relativePath: "episode.mp4")
        let file = directory.appending(path: "episode.mp4")
        try Data([0]).write(to: file)
        defaults.set(try JSONEncoder().encode([record.id: record]), forKey: "downloads.episodes")
        let progress = PlaybackProgressStore(defaults: defaults)
        progress.save(episodeID: episode.id, position: 754, duration: 1_500)
        LibraryStore(defaults: defaults).markSeen(episode, anime: anime)

        let downloads = EpisodeDownloads(api: .live, defaults: defaults, directory: directory)
        XCTAssertEqual(downloads.localURL(for: episode.id), file)
        try downloads.remove(episode.id)

        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertTrue(EpisodeDownloads(api: .live, defaults: defaults, directory: directory).records.isEmpty)
        XCTAssertEqual(PlaybackProgressStore(defaults: defaults).progress(for: episode.id)?.position, 754)
        XCTAssertTrue(LibraryStore(defaults: defaults).isSeen(episode))
    }

    @MainActor
    func testPlaybackProgressPersistsAndClearsNearCompletion() {
        let suiteName = "AnimeBoxTests.progress.\(UUID())"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = PlaybackProgressStore(defaults: defaults)
        store.save(episodeID: "episode-1", position: 754, duration: 1_500)

        let restored = PlaybackProgressStore(defaults: defaults)
        XCTAssertEqual(restored.progress(for: "episode-1")?.position, 754)
        XCTAssertEqual(PlaybackTimeFormatter.string(754), "12:34")

        restored.save(episodeID: "episode-1", position: 1_430, duration: 1_500)
        XCTAssertNil(restored.progress(for: "episode-1"))
    }

    @MainActor
    func testClearingResumePositionsPreservesWatchedStatus() {
        let suite = "AnimeBoxTests.clearResume.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let library = LibraryStore(defaults: defaults)
        let progress = PlaybackProgressStore(defaults: defaults)
        let watched = Episode(id: "watched", name: "Episode 1")
        library.markSeen(watched)
        progress.save(episodeID: watched.id, position: 120, duration: 1_500)
        progress.save(episodeID: "another-series", position: 60, duration: 1_500)

        progress.clear(episodeIDs: [watched.id, "missing"])
        let restored = PlaybackProgressStore(defaults: defaults)
        XCTAssertNil(restored.progress(for: watched.id))
        XCTAssertEqual(restored.progress(for: "another-series")?.position, 60)

        restored.clearAll()
        XCTAssertTrue(PlaybackProgressStore(defaults: defaults).entries.isEmpty)
        XCTAssertTrue(LibraryStore(defaults: defaults).isSeen(watched))
    }
}

private final class CatalogCacheFixtureProtocol: URLProtocol {
    static let catalogBody = Data(#"{"result":[{"id":"1","name":"Cloud Story"}]}"#.utf8)
    static var requests = 0
    static var status = 200
    static var body = catalogBody
    static var failure: URLError.Code?
    static var delay: TimeInterval = 0
    private static let lock = NSLock()

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        Self.requests += 1
        Self.lock.unlock()
        let status = Self.status
        let body = Self.body
        let failure = Self.failure
        DispatchQueue.global().asyncAfter(deadline: .now() + Self.delay) {
            if let failure {
                self.client?.urlProtocol(self, didFailWithError: URLError(failure))
                return
            }
            let response = HTTPURLResponse(url: self.request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
            self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            self.client?.urlProtocol(self, didLoad: body)
            self.client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}
}

private final class WatchResearchFixtureProtocol: URLProtocol {
    static var status = 200
    static var responseBody = Data()
    static var requestBody: Data?
    static var requestBodies: [Data] = []
    static var keyHeaderWasPresent = false
    static var url: URL?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.url = request.url
        Self.keyHeaderWasPresent = request.value(forHTTPHeaderField: "x-goog-api-key") != nil
        if let body = request.httpBody { Self.requestBody = body }
        else if let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var body = Data()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                body.append(buffer, count: count)
            }
            Self.requestBody = body
        }
        if let body = Self.requestBody { Self.requestBodies.append(body) }
        let response = HTTPURLResponse(url: request.url!, statusCode: Self.status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.responseBody)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
