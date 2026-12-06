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
        capture(app, "Settings")
        app.swipeUp()
        XCTAssertTrue(app.staticTexts["AIOStreams"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["OpenSubtitles v3"].exists)
        capture(app, "Add-ons settings")
        capture(app, "Settings storage and about")
    }
    @MainActor func testCompactCatchUpEpisodeRowsAndSearch() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication(); app.launch()
        app.tabBars.buttons["Episodes"].tap()
        let first = app.buttons["play-episode-anilist:97940:1"]
        let second = app.buttons["play-episode-anilist:97940:2"]
        let filler = app.buttons["play-episode-anilist:97940:29"]
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        XCTAssertEqual(first.frame.height, second.frame.height, accuracy: 1)
        XCTAssertEqual(first.frame.height, filler.frame.height, accuracy: 1)
        XCTAssertTrue(app.staticTexts["Episode 1"].exists)
        XCTAssertTrue((filler.value as? String ?? "").contains("Filler"))
        capture(app, "Episode numbers and filler badges")
        app.tabBars.buttons["Home"].tap()
        let catchUp = app.buttons["daily-catch-up"]
        XCTAssertTrue(catchUp.waitForExistence(timeout: 10))
        XCTAssertLessThan(catchUp.frame.height, 120)
        capture(app, "Compact Home catch-up")
        catchUp.tap()
        XCTAssertTrue(app.navigationBars["Daily catch-up"].waitForExistence(timeout: 5))
        capture(app, "Full catch-up page")
        app.tabBars.buttons["Discover"].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5)); search.tap(); search.typeText("black")
        XCTAssertTrue(app.staticTexts["Black Clover"].waitForExistence(timeout: 10))
        capture(app, "Black Clover search")
    }
    private func capture(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = name; shot.lifetime = .keepAlways; add(shot)
    }
}
