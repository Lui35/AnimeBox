import XCTest

final class PlaybackUITests: XCTestCase {
    @MainActor func testLoadingKeepsPlayerControlsVisibleAndOffersManualSourcesOnFailure() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments.append("--startup-failure-fixture")
        app.launch()
        let open = app.buttons["Open test episode"]
        XCTAssertTrue(open.waitForExistence(timeout: 15))
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: open)
        waitForExpectations(timeout: 15)
        open.tap()

        let loading = app.descendants(matching: .any)["episode-player-loading"].firstMatch
        XCTAssertTrue(loading.waitForExistence(timeout: 3), app.debugDescription)
        let subtitles = app.buttons["Open subtitles panel"]
        let audio = app.buttons["Open audio panel"]
        XCTAssertTrue(subtitles.exists)
        XCTAssertTrue(audio.exists)
        XCTAssertFalse(subtitles.isEnabled)
        XCTAssertFalse(audio.isEnabled)
        let slider = app.sliders["Playback position"]
        XCTAssertTrue(slider.exists)
        XCTAssertFalse(slider.isEnabled)
        let initialTimeline = slider.frame
        capture(app, "Episode controls while loading")

        XCTAssertTrue(app.staticTexts["Playback unavailable"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["Try Again"].exists)
        XCTAssertEqual(slider.frame, initialTimeline)
        let sources = app.buttons["Open sources panel"]
        XCTAssertTrue(sources.isEnabled)
        sources.tap()
        let alternative = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Other release")).firstMatch
        XCTAssertTrue(alternative.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Playback source"].exists)
        capture(app, "Shared source picker after a playback error")
    }

    @MainActor func testSubtitlePanelExpandsAnInProgressLanguageSearch() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments.append("--progressive-subtitles-fixture")
        app.launch()
        let open = app.buttons["Open test episode"]
        XCTAssertTrue(open.waitForExistence(timeout: 15))
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: open)
        waitForExpectations(timeout: 15)
        open.tap()
        let panel = app.buttons["Open subtitles panel"]
        XCTAssertTrue(panel.waitForExistence(timeout: 15))
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: panel); waitForExpectations(timeout: 15)
        panel.tap()
        let refresh = app.buttons["Find online subtitles"]
        XCTAssertTrue(refresh.exists)
        let english = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "English sample")).firstMatch
        let results = app.scrollViews["playback-inspector-results"]
        scrollTo(english, in: results)
        XCTAssertTrue(english.isHittable, app.debugDescription)
    }

    @MainActor func testSubtitleResultsTimingAndVideoPanel() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication(); app.launch()
        let open = app.buttons["Open test episode"]
        XCTAssertTrue(open.waitForExistence(timeout: 15))
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: open); waitForExpectations(timeout: 15)
        open.tap()
        let captions = app.buttons["Open subtitles panel"]
        XCTAssertTrue(captions.waitForExistence(timeout: 20), app.debugDescription)
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: captions); waitForExpectations(timeout: 20)
        let episodeVideo = app.otherElements["episode-video"]
        XCTAssertTrue(episodeVideo.exists)
        XCTAssertLessThan(episodeVideo.frame.maxY, captions.frame.minY)
        XCTAssertTrue(app.buttons["Enter full screen"].exists)
        capture(app, "Episode screen with video above controls")
        let initialVideoFrame = episodeVideo.frame
        let initialTimelineFrame = app.sliders["Playback position"].frame
        let initialCaptionsFrame = captions.frame
        let panel = app.scrollViews["playback-inspector-results"]
        captions.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        if !panel.waitForExistence(timeout: 2) {
            captions.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75)).tap()
        }
        XCTAssertTrue(panel.waitForExistence(timeout: 5), app.debugDescription)
        let videoFrame = initialVideoFrame
        let timeline = app.sliders["Playback position"]
        let timelineFrame = initialTimelineFrame
        let captionsFrame = initialCaptionsFrame
        XCTAssertEqual(episodeVideo.frame, videoFrame)
        XCTAssertEqual(timeline.frame, timelineFrame)
        XCTAssertEqual(captions.frame, captionsFrame)
        let alternate = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Release B · Arabic")).firstMatch
        scrollTo(alternate, in: panel)
        XCTAssertTrue(alternate.waitForExistence(timeout: 5), app.debugDescription)
        alternate.tap()
        XCTAssertEqual(episodeVideo.frame, videoFrame)
        XCTAssertTrue(app.buttons["Close playback panel"].exists)
        let original = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Release A · Arabic")).firstMatch
        scrollTo(original, in: panel, upward: false)
        XCTAssertTrue(original.isHittable); original.tap()
        XCTAssertEqual(episodeVideo.frame, videoFrame)
        scrollTo(alternate, in: panel)
        alternate.tap()
        app.buttons["Replay last ten seconds"].tap()
        capture(app, "Visible video while comparing subtitle files")
        let adjustments = app.buttons["Subtitle sync and appearance"]
        XCTAssertTrue(adjustments.exists); adjustments.tap()
        let later = app.buttons["Later"]
        scrollTo(later, in: panel)
        XCTAssertTrue(later.isHittable, app.debugDescription); later.tap()
        XCTAssertTrue(app.staticTexts["subtitle-delay"].label.contains("0.25"), app.debugDescription)
        capture(app, "Subtitle release and timing controls")
        let sync = app.buttons["Sync to dialogue"]
        scrollTo(sync, in: panel)
        XCTAssertTrue(sync.isHittable)
        sync.tap()
        XCTAssertTrue(app.textFields["Search subtitle text"].waitForExistence(timeout: 5))
        XCTAssertEqual(episodeVideo.frame, videoFrame)
        let line = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "هذه ترجمة الإصدار الآخر")).firstMatch
        XCTAssertTrue(line.exists); line.tap()
        let position = app.sliders["Subtitle vertical position"]
        scrollTo(position, in: panel)
        XCTAssertTrue(position.isHittable, app.debugDescription)
        position.adjust(toNormalizedSliderPosition: 0.3)
        let size = app.sliders["Subtitle text size"]
        scrollTo(size, in: panel, upward: false)
        XCTAssertTrue(size.isHittable); size.adjust(toNormalizedSliderPosition: 0.6)
        XCTAssertEqual(episodeVideo.frame, videoFrame)
        capture(app, "Live subtitle size and placement")
        app.buttons["Close playback panel"].tap()
        app.buttons["Open video panel"].tap()
        XCTAssertTrue(app.buttons["1.25×"].waitForExistence(timeout: 5)); app.buttons["1.25×"].tap()
        let fill = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Fill")).firstMatch
        scrollTo(fill, in: panel)
        XCTAssertTrue(fill.isHittable); fill.tap()
        capture(app, "Video speed aspect and enhancement")
        app.buttons["Close playback panel"].tap()
        // Pause before rotation so automatic control fading cannot race accessibility queries.
        if app.buttons["Pause"].exists { app.buttons["Pause"].tap() }
        app.buttons["Enter full screen"].tap()
        XCUIDevice.shared.orientation = .landscapeLeft
        expectation(for: NSPredicate { _, _ in app.frame.width > app.frame.height }, evaluatedWith: app)
        waitForExpectations(timeout: 20)
        if !app.buttons["Exit full screen"].exists { app.tap() }
        XCTAssertTrue(app.buttons["Exit full screen"].waitForExistence(timeout: 5), app.debugDescription)
        let fullscreenVideo = app.otherElements["fullscreen-video"]
        let fullscreenFrame = fullscreenVideo.frame
        XCTAssertGreaterThan(fullscreenFrame.width, 0)
        let videoTap = app.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.27))
        videoTap.tap()
        XCTAssertTrue(app.buttons["Exit full screen"].waitForNonExistence(timeout: 5))
        videoTap.tap()
        XCTAssertTrue(app.buttons["Exit full screen"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Open subtitles panel"].exists)
        let baseTimeline = timeline.frame
        capture(app, "Fullscreen playback controls")
        let swipeStart = app.coordinate(withNormalizedOffset: CGVector(dx: 0.52, dy: 0.76))
        let swipeEnd = app.coordinate(withNormalizedOffset: CGVector(dx: 0.52, dy: 0.41))
        swipeStart.press(forDuration: 0.05, thenDragTo: swipeEnd)
        XCTAssertTrue(app.buttons["Open subtitles panel"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(fullscreenVideo.frame, fullscreenFrame)
        XCTAssertEqual(timeline.frame, baseTimeline)
        capture(app, "Extra fullscreen controls after swiping up")
        app.buttons["Subtitle adjustments"].tap()
        let quickDelay = app.staticTexts["subtitle-delay"]
        XCTAssertTrue(quickDelay.waitForExistence(timeout: 5))
        let initialDelay = quickDelay.label
        app.buttons["Later"].tap()
        XCTAssertNotEqual(quickDelay.label, initialDelay)
        app.buttons["Earlier"].tap()
        XCTAssertEqual(quickDelay.label, initialDelay)
        let quickPosition = app.sliders["Subtitle vertical position"]
        XCTAssertTrue(quickPosition.exists)
        quickPosition.adjust(toNormalizedSliderPosition: 0.5)
        capture(app, "Fullscreen subtitle adjustments")
        app.buttons["Close subtitle adjustments"].tap()
        app.buttons["Open subtitles panel"].tap()
        let panelClose = app.buttons["Close playback panel"]
        XCTAssertTrue(panelClose.waitForExistence(timeout: 5))
        XCTAssertEqual(fullscreenVideo.frame, fullscreenFrame)
        XCTAssertEqual(timeline.frame, baseTimeline)
        capture(app, "Fullscreen subtitles over the original video")
        panelClose.tap()
        XCTAssertTrue(panelClose.waitForNonExistence(timeout: 5), app.debugDescription)
        app.buttons["Hide extra playback controls"].tap()
        XCTAssertTrue(app.buttons["Open subtitles panel"].waitForNonExistence(timeout: 5))
        let exit = app.buttons["Exit full screen"]
        if !exit.exists { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap() }
        XCTAssertTrue(exit.waitForExistence(timeout: 5), app.debugDescription)
        exit.tap()
        XCUIDevice.shared.orientation = .portrait
        app.buttons["Close player"].tap()
    }
    private func scrollTo(_ element: XCUIElement, in scroll: XCUIElement, upward: Bool = true) {
        for _ in 0..<10 {
            if element.isHittable { return }
            let direction = element.exists ? element.frame.midY > scroll.frame.midY : upward
            let top = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.52, dy: 0.22))
            let bottom = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.52, dy: 0.81))
            let start = direction ? bottom : top
            let end = direction ? top : bottom
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
        }
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.name = name; shot.lifetime = .keepAlways; add(shot)
    }
    @MainActor
    func testPhoneAudioTracksAndFullscreen() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication(); app.launch()
        let open = app.buttons["Open test episode"]
        XCTAssertTrue(open.waitForExistence(timeout: 15))
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: open); waitForExpectations(timeout: 15)
        open.tap()
        let audio = app.buttons["Open audio panel"]
        XCTAssertTrue(audio.waitForExistence(timeout: 15))
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: audio); waitForExpectations(timeout: 20)
        audio.tap()
        let english = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "English")).firstMatch
        XCTAssertTrue(english.waitForExistence(timeout: 5), app.debugDescription)
        english.tap()
        audio.tap()
        XCTAssertTrue(app.buttons["Close playback panel"].waitForNonExistence(timeout: 5))
        let pause = app.buttons["Pause"]
        if pause.exists { pause.tap() }
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 5))
        app.buttons["Enter full screen"].tap()
        XCTAssertTrue(app.buttons["Exit full screen"].waitForExistence(timeout: 10), app.debugDescription)
        XCUIDevice.shared.orientation = .landscapeLeft
        expectation(for: NSPredicate { _, _ in app.frame.width > app.frame.height }, evaluatedWith: app)
        waitForExpectations(timeout: 10)
        capture(app, "libmpv fullscreen player")
        if !app.buttons["Exit full screen"].exists { app.tap() }
        app.buttons["Exit full screen"].tap()
        XCUIDevice.shared.orientation = .portrait
        app.buttons["Close player"].tap()
        XCTAssertTrue(open.waitForExistence(timeout: 5))
    }

    @MainActor
    func testPCEnhancementAudioAndSubtitles() {
        continueAfterFailure = false
        let app = XCUIApplication(); app.launch()
        let open = app.buttons["Open test episode"]
        XCTAssertTrue(open.waitForExistence(timeout: 15))
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: open); waitForExpectations(timeout: 15)
        open.tap()
        let settings = app.buttons["Playback settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 15))
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: settings); waitForExpectations(timeout: 20)
        let video = app.buttons["Open video panel"]
        video.tap()
        let enhance = app.buttons["Enhance on Home PC"]
        scrollTo(enhance, in: app.scrollViews["playback-inspector-results"])
        XCTAssertTrue(enhance.isHittable)
        enhance.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "· Home PC")).firstMatch.waitForExistence(timeout: 40))
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: settings); waitForExpectations(timeout: 40)
        let results = app.scrollViews["playback-inspector-results"]
        app.buttons["Open audio panel"].tap()
        let english = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@", "eng")).firstMatch
        scrollTo(english, in: results)
        XCTAssertTrue(english.isHittable, app.debugDescription)
        english.tap()
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: settings); waitForExpectations(timeout: 40)
        app.buttons["Open subtitles panel"].tap()
        let embedded = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "In this video")).firstMatch
        scrollTo(embedded, in: results)
        XCTAssertTrue(embedded.isHittable, app.debugDescription)
        embedded.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.5)).tap()
        scrollTo(english, in: results)
        XCTAssertTrue(english.isHittable, app.debugDescription)
        english.tap()
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.name = "PC enhanced prototype"; shot.lifetime = .keepAlways; add(shot)
        app.buttons["Close player"].tap()
    }
}
