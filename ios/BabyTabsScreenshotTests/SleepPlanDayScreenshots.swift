import XCTest

/// SWF-180 evidence: the Sleep plan from evening to evening, its nap count, What-if, the night and the
/// page on why, in English and Swedish. Seeded sleep (naps 09:00, 12:45, 16:30; night
/// 19:30–06:30).
@MainActor
final class SleepPlanDayScreenshots: LocalUITestCase {
    private func launch(
        _ scenario: String, at time: String, locale: String, nightMode: Bool = false, extra: [String] = []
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

    private func openPlan(_ app: XCUIApplication) {
        sleepCard(app).tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["sleepPlanDayStrip"].waitForExistence(timeout: 10), "no day strip")
    }

    /// 12:00, awake after one nap: the plan, 2 naps picked, then why.
    func testAwake() {
        for locale in ["en", "sv"] {
            let app = launch("awake", at: "12:00", locale: locale)
            shot(app, "today-awake-\(locale)")
            openPlan(app)
            shot(app, "plan-awake-\(locale)")
            let naps = app.segmentedControls["sleepPlanNapCount"]
            scrollTo(naps, in: app)
            naps.buttons["2"].tap()
            expectation(for: NSPredicate(format: "isSelected == true"), evaluatedWith: naps.buttons["2"])
            waitForExpectations(timeout: 10)
            XCTAssertTrue(naps.buttons["Auto (3)"].exists, "Auto doesn't say what it would give")
            shot(app, "plan-2-naps-\(locale)")
            let why = app.buttons["sleepPlanWhy"]
            scrollTo(why, in: app)
            why.tap()
            XCTAssertTrue(app.staticTexts["sleepPlanReason"].waitForExistence(timeout: 10), "no page on why")
            shot(app, "plan-why-\(locale)")
            app.terminate()
        }
    }

    /// 03:00, asleep again after one waking, and awake after another.
    func testNight() {
        for locale in ["en", "sv"] {
            for scenario in ["splitNight", "nightWaking"] {
                let app = launch(scenario, at: "03:00", locale: locale)
                openPlan(app)
                shot(app, "plan-0300-\(scenario)-\(locale)")
                app.terminate()
            }
        }
    }

    /// No night logged: the strip starts with the night window.
    func testUnloggedNight() {
        let app = launch("unloggedNight", at: "12:00", locale: "en")
        openPlan(app)
        shot(app, "plan-no-night-en")
    }

    /// A count that doesn't fit today's wake windows shows the calm note.
    func testAdjustedNote() {
        let app = launch("awake", at: "15:00", locale: "en")
        openPlan(app)
        let naps = app.segmentedControls["sleepPlanNapCount"]
        scrollTo(naps, in: app)
        naps.buttons["4"].tap()
        let note = app.staticTexts["sleepPlanNapCountAdjusted"]
        XCTAssertTrue(note.waitForExistence(timeout: 10), "no adjusted note")
        shot(app, "plan-adjusted-en")
    }

    /// 13:20, asleep since 12:40, with "in 15 min" picked.
    func testAsleepWhatIf() {
        for locale in ["en", "sv"] {
            let app = launch("secondNap", at: "13:20", locale: locale)
            openPlan(app)
            shot(app, "plan-asleep-\(locale)")
            let choice = app.buttons["sleepPlanWhatIf-15"]
            scrollTo(choice, in: app)
            choice.tap()
            XCTAssertTrue(
                app.descendants(matching: .any)["sleepPlanWhatIfBedtime"].waitForExistence(timeout: 10), "no preview")
            shot(app, "plan-what-if-\(locale)")
            app.swipeUp()
            shot(app, "plan-what-if-2-\(locale)")
            app.terminate()
        }
    }

    /// The evening, three naps done.
    func testEvening() {
        for locale in ["en", "sv"] {
            let app = launch("evening", at: "18:30", locale: locale)
            openPlan(app)
            shot(app, "plan-evening-\(locale)")
            app.terminate()
        }
    }

    /// Night mode, and the sheet at an accessibility text size.
    func testUltraDimAndLargeText() {
        let dim = launch("awake", at: "12:00", locale: "en", nightMode: true)
        openPlan(dim)
        shot(dim, "plan-awake-night-mode")
        dim.terminate()
        let large = launch(
            "awake", at: "12:00", locale: "sv",
            extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"])
        openPlan(large)
        shot(large, "plan-ax-sv-1")
        large.swipeUp()
        shot(large, "plan-ax-sv-2")
        large.swipeUp()
        shot(large, "plan-ax-sv-3")
    }
}
