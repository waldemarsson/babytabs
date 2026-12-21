import XCTest

/// SWF-112 evidence: a Breastfeeding bar stays selected while a range switch reloads the chart
/// in place (no spinner) and its date is still charted.
@MainActor
final class ChartsReloadScreenshots: LocalUITestCase {
    func testBreastfeedingSelectionSurvivesARangeSwitch() {
        let app = launch(
            locale: "en", mode: .seedSample, extraArguments: ["-babytabs-now", "2026-12-09T14:30:00+01:00"])
        waitForHome(app)
        app.buttons["trendsButton"].tap()
        app.segmentedControls["chartsTabs"].buttons.element(boundBy: 2).tap()
        let chart = app.descendants(matching: .any)["historyChart"]
        XCTAssertTrue(chart.waitForExistence(timeout: 10), "no breastfeeding chart")
        // Today's bar is the last one.
        chart.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
        let detail = app.staticTexts["barDetail"]
        expectation(for: NSPredicate(format: "label CONTAINS %@", "Dec 9"), evaluatedWith: detail)
        waitForExpectations(timeout: 10)
        shot(app, "swf112-breast-30-selected")
        app.buttons["range-7"].tap()
        expectation(for: NSPredicate(format: "label CONTAINS %@", "Dec 9"), evaluatedWith: detail)
        waitForExpectations(timeout: 10)
        shot(app, "swf112-breast-7-still-selected")
    }
}
