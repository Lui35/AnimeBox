import XCTest

final class PlaybackUITests: XCTestCase {
    @MainActor func testSourcesResumeSwitchAndTechnicalInfo() {
        let app = launch()
        app.buttons["Episode 1"].tap()
        XCTAssertTrue(app.staticTexts["Episode 1 · The first day"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Resume at 0:06"].exists)
        let first = source("First release", in: app)
        XCTAssertTrue(first.waitForExistence(timeout: 8))
        XCTAssertTrue(first.label.contains("1080p"))
        first.tap()
        rotateFullscreen(app)
        pause(app)
        let timeline = app.sliders["Playback position"]
        XCTAssertGreaterThanOrEqual(value(timeline), 6)
        app.buttons["Open info panel"].firstMatch.tap()
        let resolution = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "320 × 180")).firstMatch
        XCTAssertTrue(resolution.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.staticTexts["Resolution"].exists)
        let info = XCTAttachment(screenshot: app.screenshot())
        info.name = "Video Info on iPhone"
        info.lifetime = .keepAlways
        add(info)
        app.buttons["Close playback panel"].tap()
        app.buttons["Open audio panel"].tap()
        let english = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "English")).firstMatch
        XCTAssertTrue(english.waitForExistence(timeout: 5))
        english.tap()
        app.buttons["Close playback panel"].tap()
        app.buttons["Go forward 15 seconds"].tap()
        let beforeSwitch = value(timeline)
        XCTAssertGreaterThan(beforeSwitch, 16)
        app.buttons["Back to Sources"].tap()
        XCUIDevice.shared.orientation = .portrait
        let second = source("Second release", in: app)
        XCTAssertTrue(second.waitForExistence(timeout: 8))
        second.tap()
        rotateFullscreen(app)
        pause(app)
        XCTAssertGreaterThanOrEqual(value(timeline), beforeSwitch - 2)
    }

    @MainActor func testSeparateSkipIntervalsAndSubtitleSwitching() {
        let app = launch()
        app.buttons["Episode 1"].tap()
        let first = source("First release", in: app)
        XCTAssertTrue(first.waitForExistence(timeout: 8))
        first.tap()
        rotateFullscreen(app)
        pause(app)
        let recap = app.buttons["skip-recap"], intro = app.buttons["skip-intro"]
        XCTAssertTrue(recap.waitForExistence(timeout: 6))
        XCTAssertFalse(intro.exists)
        recap.tap()
        XCTAssertTrue(intro.waitForExistence(timeout: 6))
        XCTAssertFalse(recap.exists)
        intro.tap()
        let timeline = app.sliders["Playback position"]
        let position = value(timeline)
        XCTAssertGreaterThanOrEqual(position, 33)
        app.buttons["Open subtitles panel"].firstMatch.tap()
        let embedded = app.buttons.containing(.staticText, identifier: "Embedded · MOV_TEXT").firstMatch
        let alternate = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Arabic fixture")).firstMatch
        XCTAssertTrue(embedded.waitForExistence(timeout: 5), app.debugDescription)
        embedded.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "· Embedded")).firstMatch.exists)
        let results = app.scrollViews["playback-inspector-results"]
        for _ in 0..<5 where !alternate.isHittable { results.swipeUp() }
        XCTAssertTrue(alternate.isHittable, app.debugDescription)
        alternate.tap()
        XCTAssertTrue(app.staticTexts["Arabic fixture"].firstMatch.waitForExistence(timeout: 5))
        for _ in 0..<5 where !app.buttons["Off"].isHittable { results.swipeDown() }
        let off = app.buttons["Off"]
        XCTAssertTrue(off.isHittable)
        off.tap()
        XCTAssertTrue(app.staticTexts["Off"].firstMatch.exists)
        app.buttons["Close playback panel"].tap()
        XCTAssertEqual(value(timeline), position, accuracy: 2)
        app.buttons["Go forward 15 seconds"].tap()
        app.buttons["Go forward 15 seconds"].tap()
        let credits = app.buttons["skip-outro"]
        XCTAssertTrue(credits.waitForExistence(timeout: 5))
        credits.tap()
        XCTAssertEqual(value(timeline), 68, accuracy: 2)
    }

    @MainActor func testFailedSourceReturnsToPickerAndNoSkipDataStillPlays() {
        let app = launch()
        app.buttons["Episode 2"].tap()
        let broken = source("Broken release", in: app)
        XCTAssertTrue(broken.waitForExistence(timeout: 8))
        broken.tap()
        rotateFullscreen(app)
        XCTAssertTrue(app.buttons["Try Again"].waitForExistence(timeout: 12))
        app.buttons["Back to Sources"].tap()
        XCUIDevice.shared.orientation = .portrait
        let first = source("First release", in: app)
        XCTAssertTrue(first.waitForExistence(timeout: 8))
        first.tap()
        rotateFullscreen(app)
        pause(app)
        XCTAssertFalse(app.buttons["skip-recap"].exists)
        XCTAssertFalse(app.buttons["skip-intro"].exists)
        XCTAssertFalse(app.buttons["skip-outro"].exists)
    }

    @MainActor private func launch() -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.buttons["Episode 1"].waitForExistence(timeout: 12))
        return app
    }

    @MainActor private func source(_ name: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
    }

    @MainActor private func rotateFullscreen(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["Back to Sources"].waitForExistence(timeout: 12))
        XCUIDevice.shared.orientation = .landscapeLeft
        expectation(for: NSPredicate { _, _ in app.frame.width > app.frame.height }, evaluatedWith: app)
        waitForExpectations(timeout: 15)
    }

    @MainActor private func pause(_ app: XCUIApplication) {
        let pause = app.buttons["Pause"]
        XCTAssertTrue(pause.waitForExistence(timeout: 14), app.debugDescription)
        pause.tap()
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 5))
    }

    @MainActor private func value(_ slider: XCUIElement) -> Double {
        let parts = (slider.value as? String ?? "").split(separator: ":").compactMap { Double($0) }
        return parts.reduce(0) { $0 * 60 + $1 }
    }
}
