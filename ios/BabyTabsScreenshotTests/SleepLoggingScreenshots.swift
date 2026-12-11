import XCTest

/// SWF-68 evidence: night/nap copy, the Sleep menu, the two sleep sheets, Ultra-Dim Night Mode, its
/// settings and the day calendar. Seeded sleep (naps 09:00, 12:45, 16:30; night 19:30–06:30).
@MainActor
final class SleepLoggingScreenshots: LocalUITestCase {
    private func launch(
        _ scenario: String, at time: String, locale: String = "en", nightMode: Bool = false, extra: [String] = []
    ) -> XCUIApplication {
        let app = launch(
            locale: locale, mode: .keepStore,
            extraArguments: [
                "-babytabs-now", "2026-11-20T\(time):00+01:00", "-babytabs-seed-sleep-history", scenario,
                "-babytabs-night-mode", nightMode ? "YES" : "NO",
            ] + extra)
        waitForHome(app)
        return app
    }

    /// AC6: the Sleep row reads the night as night, in English and Swedish; then the menu (AC1/AC3).
    func testTodayNightAndNapsAndSleepMenu() {
        let en = launch("awake", at: "14:00")
        let sleep = en.descendants(matching: .any)["status-sleep"]
        XCTAssertTrue(sleep.waitForExistence(timeout: 10))
        XCTAssertTrue(sleep.label.contains("night ·"), sleep.label)
        shot(en, "ac6-today-en")
        en.buttons["quickAction-sleep"].press(forDuration: 1.0)
        XCTAssertTrue(en.buttons["sleepMenu-logPast"].waitForExistence(timeout: 10))
        shot(en, "ac1-sleep-menu")
        en.buttons["sleepMenu-logPast"].tap()
        XCTAssertTrue(en.buttons["savePastSleepButton"].waitForExistence(timeout: 10))
        shot(en, "ac1-past-sleep-sheet")
        en.terminate()

        let sv = launch("awake", at: "14:00", locale: "sv")
        let svSleep = sv.descendants(matching: .any)["status-sleep"]
        XCTAssertTrue(svSleep.waitForExistence(timeout: 10))
        XCTAssertTrue(svSleep.label.contains("natt ·"), svSleep.label)
        shot(sv, "ac6-today-sv")
    }

    /// AC2, AC4, AC5, AC7: a running nap: its row, the sheet with chips and a note, a past sleep
    /// that overlaps it, the stop confirmation, and the sheet at a large text size.
    func testRunningNapSheets() {
        let app = launch("asleep", at: "09:20", extra: ["-babytabs-saved-delay", "8"])
        let sleep = app.descendants(matching: .any)["status-sleep"]
        XCTAssertTrue(sleep.waitForExistence(timeout: 10))
        shot(app, "ac5-running-row")

        app.buttons["quickAction-sleep"].press(forDuration: 1.0)
        app.buttons["sleepMenu-logPast"].tap()
        let save = app.buttons["savePastSleepButton"]
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        save.tap()
        XCTAssertTrue(app.staticTexts["errorMessage"].waitForExistence(timeout: 10))
        shot(app, "ac2-past-sleep-overlap-error")
        app.buttons["cancelPastSleepButton"].tap()

        sleep.tap()
        let stop = app.buttons["stopSleepButton"]
        XCTAssertTrue(stop.waitForExistence(timeout: 10))
        app.buttons["backdate-5"].tap()
        type("Fell asleep in the pram", into: app.textFields["runningSleepNoteField"])
        shot(app, "ac4-running-sheet")
        stop.tap()
        XCTAssertTrue(app.staticTexts["savedTitle"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts["savedTitle"].label, "Nap logged")
        shot(app, "ac7-nap-logged")
        app.terminate()

        let large = launch(
            "asleep", at: "09:20", extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"])
        large.descendants(matching: .any)["status-sleep"].tap()
        XCTAssertTrue(large.buttons["stopSleepButton"].waitForExistence(timeout: 10))
        shot(large, "ac4-running-sheet-xxxlarge")
    }

    /// AC9: Ultra-Dim at 03:00 with a running night sleep, its sheet, and the Settings rows; then
    /// the day calendar (AC10).
    func testUltraDimAndCalendar() {
        let app = launch("nightWaking", at: "03:00", nightMode: true)
        app.buttons["quickAction-sleep"].press(forDuration: 1.0)
        app.buttons["sleepMenu-started10m"].tap()
        let sleep = app.buttons["quickAction-sleep"]
        expectation(for: NSPredicate(format: "value == %@", "Running"), evaluatedWith: sleep)
        waitForExpectations(timeout: 10)
        shot(app, "ac9-today-ultradim-0300")
        app.descendants(matching: .any)["status-sleep"].tap()
        XCTAssertTrue(app.buttons["stopSleepButton"].waitForExistence(timeout: 10))
        shot(app, "ac9-running-sheet-ultradim")
        dismissSheet(app)

        app.buttons["calendarButton"].tap()
        XCTAssertTrue(app.datePickers["dayCalendar"].waitForExistence(timeout: 10))
        shot(app, "ac10-calendar-popover")
        app.terminate()

        let settings = launch("awake", at: "14:00", extra: ["-babytabs-night-mode-schedule", "YES"])
        settings.buttons["accountButton"].tap()
        let toggle = settings.switches["nightModeToggle"]
        scrollTo(toggle, in: settings)
        shot(settings, "ac9-settings-display")
    }
}
