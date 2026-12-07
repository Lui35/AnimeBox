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
        let playback = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Playback")).firstMatch
        XCTAssertTrue(playback.isHittable)
        playback.tap()
        XCTAssertTrue(app.navigationBars["Playback"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Preferred audio"].exists)
        let fullscreenTools = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Fullscreen tools")).firstMatch
        XCTAssertTrue(fullscreenTools.exists)
        XCTAssertTrue(app.staticTexts["Skip interval"].exists)
        fullscreenTools.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)).tap()
        let tapOption = app.buttons["On tap"]
        XCTAssertTrue(tapOption.waitForExistence(timeout: 5))
        tapOption.tap()
        XCTAssertTrue(app.staticTexts["On tap"].exists)
        capture(app, "Playback settings and fullscreen preferences")
        app.navigationBars["Playback"].buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        let addons = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Add-ons")).firstMatch
        XCTAssertTrue(addons.isHittable); addons.tap()
        XCTAssertTrue(app.navigationBars["Add-ons"].waitForExistence(timeout: 5))
        for name in ["AIOStreams", "OpenSubtitles v3", "SubSense", "OpenSubtitles v3+"] {
            let toggle = app.switches["Enable " + name]
            for _ in 0..<4 { if toggle.isHittable { break }; app.swipeUp() }
            XCTAssertTrue(toggle.exists, app.debugDescription)
            if name == "SubSense" || name == "OpenSubtitles v3+" {
                toggle.tap(); XCTAssertEqual(toggle.value as? String, "0")
                toggle.tap(); XCTAssertEqual(toggle.value as? String, "1")
            }
        }
        let metadata = app.buttons["Configure AIO Metadata"]
        for _ in 0..<4 { if metadata.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(metadata.isHittable)
        capture(app, "Installed add-ons and independent toggles")
        metadata.tap()
        XCTAssertTrue(app.secureTextFields["AIO Metadata manifest URL"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Verify and save"].isEnabled)
        app.buttons["Cancel"].tap()
        let add = app.buttons["Add add-on"]
        for _ in 0..<4 { if add.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(add.isHittable)
        add.tap()
        XCTAssertTrue(app.secureTextFields["Add-on manifest URL"].waitForExistence(timeout: 5))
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
