import XCTest

/// SWF-70 evidence: the Sleep tab's pattern, KPIs and totals, and today's split in the Sleep plan.
/// Seeded `pattern` history: five weeks, split nights, nothing logged 9 days back.
@MainActor
final class SleepChartsScreenshots: LocalUITestCase {
    private func openSleepTab(locale: String, extra: [String] = []) -> XCUIApplication {
        let app = launch(
            locale: locale, mode: .keepStore,
            extraArguments: [
                "-babytabs-now", "2026-11-20T14:00:00+01:00", "-babytabs-seed-sleep-history", "pattern",
            ] + extra)
        waitForHome(app)
        app.buttons["trendsButton"].tap()
        app.segmentedControls["chartsTabs"].buttons.element(boundBy: 1).tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["sleepPatternChart"].waitForExistence(timeout: 10), "no pattern chart")
        return app
    }

    /// AC1, AC3, AC4, AC5, AC8.
    func testSleepCharts() {
        for locale in ["en", "sv"] {
            let app = openSleepTab(locale: locale)
            shot(app, "charts-pattern-\(locale)")
            if locale == "en" {
                let chart = app.descendants(matching: .any)["sleepPatternChart"]
                // The row 6 days back (rows run 13 → 0 top to bottom over 14 days).
                chart.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.62)).tap()
                let detail = app.staticTexts["patternDetail"]
                expectation(for: NSPredicate(format: "label CONTAINS %@", "night"), evaluatedWith: detail)
                waitForExpectations(timeout: 10)
                shot(app, "charts-pattern-selected-en")
                app.buttons["patternRange-30"].tap()
                shot(app, "charts-pattern-30-en")
            }
            app.swipeUp()
            XCTAssertTrue(app.descendants(matching: .any)["historyChart"].waitForExistence(timeout: 10), "no totals")
            shot(app, "charts-totals-\(locale)")
            app.terminate()
        }
    }

    /// AC8: the largest text size used for evidence; KPI tiles wrap rather than truncate.
    func testSleepChartsAccessibilityText() {
        let app = openSleepTab(
            locale: "en", extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"])
        shot(app, "charts-pattern-en-ax3")
        app.swipeUp()
        shot(app, "charts-kpis-en-ax3")
        app.swipeUp()
        shot(app, "charts-totals-en-ax3")
    }

    /// AC7: today's night/nap split in the Sleep plan.
    func testSleepPlanSplit() {
        let app = launch(sleep: "pattern", at: "14:00")
        app.buttons["sleepPredictionLine"].tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["sleepPlanTodaySplit"].waitForExistence(timeout: 10), "no split line")
        shot(app, "sleep-plan-split-en")
    }
}
