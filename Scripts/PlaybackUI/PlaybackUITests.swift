import XCTest

final class PlaybackUITests: XCTestCase {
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
