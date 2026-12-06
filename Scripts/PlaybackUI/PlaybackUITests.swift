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
        XCTAssertTrue(english.waitForExistence(timeout: 20), app.debugDescription)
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
        captions.tap()
        let preview = app.otherElements["subtitle-comparison-video"]
        XCTAssertTrue(preview.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertGreaterThan(preview.frame.height, 80)
        let alternate = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Release B · Arabic")).firstMatch
        for _ in 0..<4 { if alternate.exists && alternate.isHittable { break }; app.scrollViews["playback-inspector-results"].swipeUp() }
        XCTAssertTrue(alternate.waitForExistence(timeout: 5), app.debugDescription)
        alternate.tap()
        XCTAssertTrue(preview.exists)
        XCTAssertTrue(app.buttons["Close playback panel"].exists)
        let original = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Release A · Arabic")).firstMatch
        if !original.isHittable { app.scrollViews["playback-inspector-results"].swipeDown() }
        XCTAssertTrue(original.isHittable); original.tap()
        XCTAssertTrue(preview.exists)
        if !alternate.isHittable { app.scrollViews["playback-inspector-results"].swipeUp() }
        alternate.tap()
        app.buttons["Replay last ten seconds"].tap()
        capture(app, "Visible video while comparing subtitle files")
        let adjustments = app.buttons["Subtitle sync and appearance"]
        XCTAssertTrue(adjustments.exists); adjustments.tap()
        let later = app.buttons["Later"]
        for _ in 0..<4 { if later.exists && later.isHittable { break }; app.scrollViews["playback-inspector-results"].swipeUp() }
        XCTAssertTrue(later.exists, app.debugDescription); later.tap()
        XCTAssertTrue(app.staticTexts["subtitle-delay"].label.contains("0.25"), app.debugDescription)
        capture(app, "Subtitle release and timing controls")
        app.buttons["Sync to dialogue"].tap()
        XCTAssertTrue(app.textFields["Search subtitle text"].waitForExistence(timeout: 5)); XCTAssertTrue(preview.exists)
        let line = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "هذه ترجمة الإصدار الآخر")).firstMatch
        XCTAssertTrue(line.exists); line.tap()
        let position = app.sliders["Subtitle vertical position"]
        for _ in 0..<5 { if position.isHittable { break }; app.scrollViews["playback-inspector-results"].swipeUp() }
        XCTAssertTrue(position.isHittable, app.debugDescription)
        position.adjust(toNormalizedSliderPosition: 0.3)
        let size = app.sliders["Subtitle text size"]
        if !size.isHittable { app.scrollViews["playback-inspector-results"].swipeDown() }
        XCTAssertTrue(size.isHittable); size.adjust(toNormalizedSliderPosition: 0.6)
        XCTAssertTrue(preview.exists)
        capture(app, "Live subtitle size and placement")
        app.buttons["Close playback panel"].tap()
        app.buttons["Open video panel"].tap()
        XCTAssertTrue(app.buttons["1.25×"].waitForExistence(timeout: 5)); app.buttons["1.25×"].tap()
        let fill = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Fill")).firstMatch
        XCTAssertTrue(fill.exists); fill.tap()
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
        if !app.buttons["Open subtitles panel"].isHittable { app.tap() }
        XCTAssertTrue(app.buttons["Open subtitles panel"].exists)
        capture(app, "AnimeBox landscape player")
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
        XCTAssertTrue(app.buttons["Close playback panel"].waitForExistence(timeout: 5))
        XCTAssertTrue(preview.exists)
        XCTAssertLessThan(preview.frame.maxX, app.frame.width * 0.7)
        let panelClose = app.buttons["Close playback panel"]
        XCTAssertGreaterThan(panelClose.frame.minX, preview.frame.maxX)
        XCTAssertLessThanOrEqual(panelClose.frame.maxX, app.frame.width)
        capture(app, "Landscape subtitle results beside video")
        panelClose.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(panelClose.waitForNonExistence(timeout: 5), app.debugDescription)
        let exit = app.buttons["Exit full screen"]
        if !exit.exists { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap() }
        XCTAssertTrue(exit.waitForExistence(timeout: 5), app.debugDescription)
        exit.tap()
        XCUIDevice.shared.orientation = .portrait
        app.buttons["Close player"].tap()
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
        app.buttons["Close playback panel"].tap()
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
        settings.tap()
        app.buttons["Play on Home PC"].tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "· Home PC")).firstMatch.waitForExistence(timeout: 40))
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: settings); waitForExpectations(timeout: 40)
        settings.tap()
        let audio = app.buttons["PC audio"]
        XCTAssertTrue(audio.waitForExistence(timeout: 20), app.debugDescription); audio.tap()
        let english = app.buttons["eng"]
        XCTAssertTrue(english.waitForExistence(timeout: 5), app.debugDescription); english.tap()
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: settings); waitForExpectations(timeout: 40)
        settings.tap(); app.buttons["PC subtitles"].tap()
        let subtitle = app.buttons["eng"].firstMatch
        XCTAssertTrue(subtitle.waitForExistence(timeout: 5), app.debugDescription); subtitle.tap()
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.name = "PC enhanced prototype"; shot.lifetime = .keepAlways; add(shot)
        app.buttons["Close player"].tap()
    }
}
