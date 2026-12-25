import XCTest

/// SWF-181 evidence: Trends' three pages in Swedish and English, and the Sleep plan's split.
/// Seeded `pattern` history: 100 days, split nights, nothing logged 9 days back, six feeds a day.
@MainActor
final class SleepChartsScreenshots: LocalUITestCase {
    private func openTrends(
        _ scenario: String = "pattern", locale: String, nightMode: Bool = false, extra: [String] = []
    )
        -> XCUIApplication
    {
        let app = launch(
            locale: locale, mode: .keepStore,
            extraArguments: [
                "-babytabs-now", "2026-11-20T14:00:00+01:00", "-babytabs-seed-sleep-history", scenario,
                "-babytabs-night-mode", nightMode ? "YES" : "NO",
            ] + extra)
        waitForHome(app)
        app.buttons["trendsButton"].tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["sleepPatternChart"].waitForExistence(timeout: 10), "no pattern chart")
        return app
    }

    private func tapPattern(_ app: XCUIApplication, contains text: String) {
        app.descendants(matching: .any)["sleepPatternChart"]
            .coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)).tap()
        let detail = app.staticTexts["patternDetail"]
        expectation(for: NSPredicate(format: "label CONTAINS %@", text), evaluatedWith: detail)
        waitForExpectations(timeout: 10)
    }

    private func sleepAndBreastfeeding(_ locale: String, night: String) {
        let app = openTrends(locale: locale)
        tapPattern(app, contains: night)
        shot(app, "sleep-14-top-\(locale)")
        app.swipeUp()
        app.swipeUp()
        shot(app, "sleep-14-bottom-\(locale)")
        app.swipeDown()
        app.swipeDown()
        selectTrendsTab(app, 1)
        let chart = app.descendants(matching: .any)["historyChart"]
        XCTAssertTrue(chart.waitForExistence(timeout: 10), "no breastfeeding chart")
        chart.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)).tap()
        shot(app, "breastfeeding-14-\(locale)")
    }

    private func weight(_ locale: String) {
        let app = launch(
            locale: locale, mode: .seedSample,
            extraArguments: ["-babytabs-now", "2026-12-09T14:30:00+01:00", "-babytabs-night-mode", "NO"])
        waitForHome(app)
        app.buttons["trendsButton"].tap()
        selectTrendsTab(app, 2)
        XCTAssertTrue(app.buttons["weightRow"].firstMatch.waitForExistence(timeout: 10), "no weight list")
        shot(app, "weight-\(locale)")
    }

    func testSwedish() {
        sleepAndBreastfeeding("sv", night: "natt")
        weight("sv")
    }

    func testEnglish() {
        sleepAndBreastfeeding("en", night: "night")
        weight("en")
    }

    func testRanges() {
        let app = openTrends(locale: "sv")
        app.buttons["range-90"].tap()
        tapPattern(app, contains: "natt")
        shot(app, "sleep-90-sv")
        app.terminate()

        // Three weeks of logs: nothing to compare 30 days with.
        let short = openTrends("awake", locale: "sv")
        short.buttons["range-30"].tap()
        expectation(
            for: NSPredicate(format: "label ENDSWITH %@", "i snitt"),
            evaluatedWith: short.descendants(matching: .any)["trendsHeadline"])
        waitForExpectations(timeout: 10)
        shot(short, "sleep-too-little-data-sv")
    }

    func testNightMode() {
        let app = openTrends(locale: "sv", nightMode: true)
        tapPattern(app, contains: "natt")
        shot(app, "sleep-14-night-mode-sv")
    }

    /// Tiles wrap rather than truncate at a large text size.
    func testAccessibilityText() {
        let app = openTrends(
            locale: "en", extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"])
        shot(app, "sleep-en-ax3")
        app.swipeUp()
        shot(app, "sleep-tiles-en-ax3")
    }

    /// SWF-70 AC7: today's night/nap split in the Sleep plan.
    func testSleepPlanSplit() {
        let app = launch(sleep: "pattern", at: "14:00")
        sleepCard(app).tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["sleepPlanTodaySplit"].waitForExistence(timeout: 10), "no split line")
        shot(app, "sleep-plan-split-en")
    }
}
