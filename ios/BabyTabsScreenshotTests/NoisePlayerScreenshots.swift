import XCTest

/// SWF-74 evidence: Today's Sounds button idle and playing, the running sleep drawer's Sounds row, and
/// the Sounds sheet in English, Swedish, Ultra-Dim and XXXL. A nap running since 09:00.
@MainActor
final class NoisePlayerScreenshots: LocalUITestCase {
    private func launch(locale: String = "en", nightMode: Bool = false, extra: [String] = []) -> XCUIApplication {
        let app = launch(
            locale: locale, mode: .keepStore,
            extraArguments: [
                "-babytabs-now", "2026-11-20T09:20:00+01:00", "-babytabs-seed-sleep-history", "asleep",
                "-babytabs-night-mode", nightMode ? "YES" : "NO",
            ] + extra)
        waitForHome(app)
        return app
    }

    private func openDrawer(_ app: XCUIApplication) {
        app.buttons["runningSleepRow"].tap()
        XCTAssertTrue(app.buttons["soundsRow"].waitForExistence(timeout: 10))
    }

    private func openSounds(_ app: XCUIApplication) {
        app.buttons["soundsButton"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["soundsSheet"].waitForExistence(timeout: 10))
    }

    /// AC5: idle header, the drawer's row, the sheet stopped and playing, and the playing header.
    func testEnglishFlow() {
        let app = launch()
        XCTAssertTrue(app.buttons["soundsButton"].waitForExistence(timeout: 10))
        shot(app, "ac5-1-today-idle")
        openDrawer(app)
        shot(app, "ac5-2-running-sleep-row")
        app.buttons["soundsRow"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["soundsSheet"].waitForExistence(timeout: 10))
        shot(app, "ac5-3-sounds-en")
        app.buttons["soundPlayButton"].tap()
        let status = app.staticTexts["soundPlayStatus"]
        expectation(for: NSPredicate(format: "label CONTAINS 'left'"), evaluatedWith: status)
        waitForExpectations(timeout: 10)
        shot(app, "ac5-4-sounds-en-playing")
        dismissSheet(app)
        let button = app.buttons["soundsButton"]
        expectation(for: NSPredicate(format: "value == 'Playing'"), evaluatedWith: button)
        waitForExpectations(timeout: 10)
        shot(app, "ac5-5-today-playing")
        openDrawer(app)
        shot(app, "ac5-6-running-sleep-row-playing")
    }

    func testSwedish() {
        let app = launch(locale: "sv")
        openSounds(app)
        shot(app, "ac5-7-sounds-sv")
    }

    func testUltraDim() {
        let app = launch(nightMode: true)
        openDrawer(app)
        app.buttons["soundsRowPlayButton"].tap()
        shot(app, "ac5-8-running-sleep-row-dim")
        app.buttons["soundsRow"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["soundsSheet"].waitForExistence(timeout: 10))
        shot(app, "ac5-9-sounds-dim")
        dismissSheet(app)
        XCTAssertTrue(app.buttons["soundsButton"].waitForExistence(timeout: 10))
        shot(app, "ac5-10-today-dim-playing")
    }

    func testExtraLargeText() {
        let app = launch(
            locale: "sv", extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"])
        openSounds(app)
        shot(app, "ac5-11-sounds-sv-xxxl")
        app.swipeUp()
        shot(app, "ac5-12-sounds-sv-xxxl-scrolled")
        dismissSheet(app)
        openDrawer(app)
        shot(app, "ac5-13-running-sleep-row-sv-xxxl")
    }
}
