import XCTest

final class PlaybackUITests: XCTestCase {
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
        capture(app, "AnimeBox player controls")
        captions.tap()
        let alternate = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Release B · Arabic")).firstMatch
        for _ in 0..<4 { if alternate.exists && alternate.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(alternate.waitForExistence(timeout: 5), app.debugDescription)
        alternate.tap()
        let adjustments = app.buttons["Sync & appearance"]
        for _ in 0..<4 { if adjustments.exists && adjustments.isHittable { break }; app.swipeDown() }
        XCTAssertTrue(adjustments.exists); adjustments.tap()
        let later = app.buttons["Later"]
        for _ in 0..<4 { if later.exists && later.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(later.exists, app.debugDescription); later.tap()
        XCTAssertTrue(app.staticTexts["subtitle-delay"].label.contains("0.25"), app.debugDescription)
        capture(app, "Subtitle release and timing controls")
        app.buttons["Sync to dialogue"].tap()
        XCTAssertTrue(app.navigationBars["Sync to dialogue"].waitForExistence(timeout: 5))
        let line = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "هذه ترجمة الإصدار الآخر")).firstMatch
        XCTAssertTrue(line.exists); line.tap()
        app.buttons["Close playback panel"].tap()
        app.buttons["Open video panel"].tap()
        XCTAssertTrue(app.buttons["1.25×"].waitForExistence(timeout: 5)); app.buttons["1.25×"].tap()
        let fill = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Fill")).firstMatch
        XCTAssertTrue(fill.exists); fill.tap()
        capture(app, "Video speed aspect and enhancement")
        app.buttons["Close playback panel"].tap()
        app.buttons["Enter full screen"].tap()
        expectation(for: NSPredicate { _, _ in app.frame.width > app.frame.height }, evaluatedWith: app)
        waitForExpectations(timeout: 20)
        if !app.buttons["Exit full screen"].exists { app.tap() }
        XCTAssertTrue(app.buttons["Exit full screen"].waitForExistence(timeout: 5), app.debugDescription)
        if !app.buttons["Open subtitles panel"].isHittable { app.tap() }
        XCTAssertTrue(app.buttons["Open subtitles panel"].exists)
        capture(app, "AnimeBox landscape player")
        // Refresh the three-second visibility window after screenshot/automation delays.
        let backdrop = app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
        if app.buttons["Open subtitles panel"].exists { backdrop.tap() }
        backdrop.tap()
        XCTAssertTrue(app.buttons["Open subtitles panel"].waitForExistence(timeout: 2))
        app.buttons["Open subtitles panel"].tap()
        XCTAssertTrue(app.buttons["Close playback panel"].waitForExistence(timeout: 5))
        capture(app, "Landscape subtitle results")
        app.buttons["Close playback panel"].tap()
        if !app.buttons["Exit full screen"].isHittable { app.tap() }
        app.buttons["Exit full screen"].tap()
        XCUIDevice.shared.orientation = .portrait
        app.buttons["Close player"].tap()
    }
    private func capture(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = name; shot.lifetime = .keepAlways; add(shot)
    }
    @MainActor
    func testPhoneAudioSubtitlesAnime4KAndFullscreen() {
        continueAfterFailure = false
        let app = XCUIApplication(); app.launch()
        let open = app.buttons["Open test episode"]
        XCTAssertTrue(open.waitForExistence(timeout: 15))
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: open); waitForExpectations(timeout: 15)
        open.tap()
        let settings = app.buttons["Playback settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 15), app.debugDescription)
        settings.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["Audio"].waitForExistence(timeout: 10), app.debugDescription)
        app.buttons["Audio"].tap()
        XCTAssertTrue(app.buttons["English"].waitForExistence(timeout: 5), app.debugDescription)
        app.buttons["English"].tap()
        settings.tap(); app.buttons["Subtitles"].tap()
        let subtitle = app.buttons["English"].firstMatch
        XCTAssertTrue(subtitle.waitForExistence(timeout: 5), app.debugDescription); subtitle.tap()
        // The overlay is shared by the AVPlayer and Metal paths.
        settings.tap(); app.buttons["Anime4K on this iPhone"].tap()
        let fast = app.buttons["Mode A (Fast)"]
        XCTAssertTrue(fast.waitForExistence(timeout: 5), app.debugDescription); fast.tap()
        app.buttons["Enter full screen"].tap()
        XCTAssertTrue(app.buttons["Exit full screen"].waitForExistence(timeout: 10), app.debugDescription)
        XCUIDevice.shared.orientation = .landscapeLeft
        expectation(for: NSPredicate { _, _ in app.frame.width > app.frame.height }, evaluatedWith: app)
        waitForExpectations(timeout: 10)
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "Anime4K fullscreen prototype"; shot.lifetime = .keepAlways; add(shot)
        app.buttons["Exit full screen"].tap()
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
        XCTAssertTrue(settings.waitForExistence(timeout: 15)); settings.tap()
        app.buttons["Play on Home PC"].tap()
        XCTAssertTrue(app.sliders["Playback position"].waitForExistence(timeout: 40), app.debugDescription)
        settings.tap()
        let audio = app.buttons["PC audio"]
        XCTAssertTrue(audio.waitForExistence(timeout: 20), app.debugDescription); audio.tap()
        let english = app.buttons["eng"]
        XCTAssertTrue(english.waitForExistence(timeout: 5), app.debugDescription); english.tap()
        XCTAssertTrue(app.sliders["Playback position"].waitForExistence(timeout: 40), app.debugDescription)
        settings.tap(); app.buttons["PC subtitles"].tap()
        let subtitle = app.buttons["eng"].firstMatch
        XCTAssertTrue(subtitle.waitForExistence(timeout: 5), app.debugDescription); subtitle.tap()
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "PC enhanced prototype"; shot.lifetime = .keepAlways; add(shot)
        app.buttons["Close player"].tap()
    }
}
