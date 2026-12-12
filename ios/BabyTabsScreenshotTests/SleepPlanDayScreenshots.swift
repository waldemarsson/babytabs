import XCTest

/// SWF-72 evidence: the Sleep plan's 24-hour strip, nap-count controls, Compare and What-if, and
/// Today's progress accent, in English and Swedish. Seeded sleep (naps 09:00, 12:45, 16:30; night
/// 19:30–06:30).
@MainActor
final class SleepPlanDayScreenshots: LocalUITestCase {
    private func launch(_ scenario: String, at time: String, locale: String, extra: [String] = []) -> XCUIApplication {
        let app = launch(
            locale: locale, mode: .keepStore,
            extraArguments: [
                "-babytabs-now", "2026-11-20T\(time):00+01:00", "-babytabs-seed-sleep-history", scenario,
            ] + extra)
        waitForHome(app)
        return app
    }

    private func openPlan(_ app: XCUIApplication) {
        let line = app.buttons["sleepPredictionLine"]
        XCTAssertTrue(line.waitForExistence(timeout: 10), "no prediction line")
        line.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["sleepPlanDayStrip"].waitForExistence(timeout: 10), "no day strip")
    }

    /// AC1, AC5, AC6, AC8: awake: Today's accent, the strip, 3 naps chosen, then Compare open.
    func testAwakeStripControlsAndCompare() {
        for locale in ["en", "sv"] {
            let app = launch("awake", at: "12:00", locale: locale)
            shot(app, "swf72-ac8-today-awake-\(locale)")
            openPlan(app)
            shot(app, "swf72-ac1-plan-awake-\(locale)")
            let naps = app.segmentedControls["sleepPlanNapCount"]
            scrollTo(naps, in: app)
            naps.buttons["2"].tap()
            app.swipeUp()
            shot(app, "swf72-ac5-naps-2-\(locale)")
            naps.buttons["Auto"].tap()
            let compare = app.switches["sleepPlanCompareToggle"]
            scrollTo(compare, in: app)
            compare.switches.firstMatch.tap()
            XCTAssertTrue(app.buttons["sleepPlanCompareUse"].waitForExistence(timeout: 10), "no Use this")
            shot(app, "swf72-ac6-compare-\(locale)")
            app.terminate()
        }
    }

    /// AC5: a count that doesn't fit today's wake windows shows the calm note.
    func testAdjustedNote() {
        let app = launch("awake", at: "07:30", locale: "en")
        openPlan(app)
        let naps = app.segmentedControls["sleepPlanNapCount"]
        scrollTo(naps, in: app)
        naps.buttons["1"].tap()
        let note = app.staticTexts["sleepPlanNapCountAdjusted"]
        XCTAssertTrue(note.waitForExistence(timeout: 10), "no adjusted note")
        shot(app, "swf72-ac5-adjusted-en")
    }

    /// AC1, AC7: a running nap with What-if +15m.
    func testAsleepWhatIf() {
        for locale in ["en", "sv"] {
            let app = launch("asleep", at: "09:40", locale: locale)
            shot(app, "swf72-ac8-today-asleep-\(locale)")
            openPlan(app)
            shot(app, "swf72-ac1-plan-asleep-\(locale)")
            let chip = app.buttons["sleepPlanWhatIf-15"]
            scrollTo(chip, in: app)
            chip.tap()
            XCTAssertTrue(
                app.descendants(matching: .any)["sleepPlanWhatIfBedtime"].waitForExistence(timeout: 10), "no preview")
            app.swipeUp()
            shot(app, "swf72-ac7-whatif-\(locale)")
            app.terminate()
        }
    }

    /// AC1: the evening, three naps done.
    func testEvening() {
        for locale in ["en", "sv"] {
            let app = launch("evening", at: "18:30", locale: locale)
            openPlan(app)
            shot(app, "swf72-ac1-plan-evening-\(locale)")
            app.terminate()
        }
    }

    /// AC8, AC9: Ultra-Dim turns the accent amber; the sheet at an accessibility text size.
    func testUltraDimAndLargeText() {
        let dim = launch("awake", at: "12:00", locale: "en", extra: ["-babytabs-night-mode", "YES"])
        shot(dim, "swf72-ac8-today-ultradim")
        dim.terminate()
        let large = launch(
            "awake", at: "12:00", locale: "sv",
            extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"])
        openPlan(large)
        shot(large, "swf72-ac9-plan-ax-sv-1")
        large.swipeUp()
        shot(large, "swf72-ac9-plan-ax-sv-2")
        large.swipeUp()
        shot(large, "swf72-ac9-plan-ax-sv-3")
    }
}
