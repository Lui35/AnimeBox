import XCTest

final class InterfaceUITests: XCTestCase {
    @MainActor func testLibrarySettingsAndEditor() {
        continueAfterFailure = false
        let app = XCUIApplication(); app.launch()
        XCTAssertTrue(app.navigationBars["Library"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Frieren: Beyond Journey’s End"].waitForExistence(timeout: 10))
        capture(app, "Library")
        let menu = app.buttons["Edit Frieren: Beyond Journey’s End"]
        menu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let edit = app.buttons["Edit entry"]
        if !edit.waitForExistence(timeout: 5) { menu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        XCTAssertTrue(edit.waitForExistence(timeout: 10))
        edit.tap()
        XCTAssertTrue(app.navigationBars["Edit entry"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Episode progress"].exists)
        capture(app, "AniList entry editor")
        app.buttons["Cancel"].tap()
        app.buttons["Settings"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Playback sources"].exists)
        capture(app, "Settings")
        app.swipeUp()
        capture(app, "Settings storage and about")
    }
    private func capture(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = name; shot.lifetime = .keepAlways; add(shot)
    }
}
