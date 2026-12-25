import XCTest

/// R7: Trends opens on Sleep, a pattern row shows its details, Breastfeeding renders, and weight rows
/// edit and delete;
/// R10: the Development screen's leap action changes the leap's status.
@MainActor
final class ChartsAndDevelopmentUITests: LocalUITestCase {
    func testWeightEditDeleteHistoryTabsAndLeapMark() {
        let app = launch(
            locale: "en", mode: .seedSample, extraArguments: ["-babytabs-now", "2026-12-09T14:30:00+01:00"])
        waitForHome(app, baby: "Freja")

        // Trends opens on Sleep, at 14 days; Breastfeeding has its own range.
        app.buttons["trendsButton"].tap()
        let pattern = app.descendants(matching: .any)["sleepPatternChart"]
        XCTAssertTrue(pattern.waitForExistence(timeout: 10), "R7: Trends didn't open on Sleep")
        XCTAssertTrue(app.buttons["range-14"].isSelected, "R7: Sleep didn't start at 14 days")
        app.buttons["range-90"].tap()
        // The latest row, at the bottom of the plot: today, with its nap.
        pattern.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.93)).tap()
        let detail = app.staticTexts["patternDetail"]
        expectation(for: NSPredicate(format: "label CONTAINS %@", "1 nap"), evaluatedWith: detail)
        waitForExpectations(timeout: 10)
        selectTrendsTab(app, 1)
        XCTAssertTrue(
            app.descendants(matching: .any)["historyChart"].waitForExistence(timeout: 10), "R7: no breastfeeding chart")
        XCTAssertTrue(app.buttons["range-14"].isSelected, "R7: Breastfeeding shares Sleep's range")

        // Weight is last.
        selectTrendsTab(app, 2)
        let weightRows = app.buttons.matching(identifier: "weightRow")
        XCTAssertTrue(weightRows.firstMatch.waitForExistence(timeout: 10), "R7: no weight list")
        XCTAssertEqual(weightRows.count, 3)

        // The newest weight (5 200 g) → 5 350 g.
        weightRows.firstMatch.tap()
        let gramsField = app.textFields["gramsField"]
        XCTAssertTrue(gramsField.waitForExistence(timeout: 10), "R7: no edit weight sheet")
        XCTAssertEqual(gramsField.value as? String, "5200")
        clearAndType("5350", into: gramsField)
        // A tap fired while the number pad is still sliding in can miss Save under CI lag.
        let save = app.buttons["saveWeightButton"]
        expectation(for: NSPredicate(format: "isEnabled == true AND hittable == true"), evaluatedWith: save)
        // 30 s like the row check below: a slow runner timed out here at 10 s (run 48904441883).
        waitForExpectations(timeout: 30)
        save.tap()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: gramsField)
        waitForExpectations(timeout: 10)
        // 30 s: on the CI runner one query of the Charts screen took ~9 s, so a 10 s wait could
        // time out while the row already read 5 350 g (PR #99's first CI run, screen recording).
        expectation(for: NSPredicate(format: "label CONTAINS %@", "5 350 g"), evaluatedWith: weightRows.firstMatch)
        waitForExpectations(timeout: 30)

        // Delete it behind a confirmation.
        weightRows.firstMatch.tap()
        let deleteWeight = app.buttons["deleteWeightButton"]
        XCTAssertTrue(deleteWeight.waitForExistence(timeout: 10), "R7: no delete weight button")
        deleteWeight.tap()
        app.alerts.buttons["confirmDeleteWeightButton"].firstMatch.tap()
        expectation(for: NSPredicate(format: "count == 2"), evaluatedWith: weightRows)
        waitForExpectations(timeout: 10)

        goBack(app)

        // R10: Development → leap 2's action moves its status on.
        let devCard = app.buttons["developmentCard"]
        XCTAssertTrue(devCard.waitForExistence(timeout: 10), "R10: no development card")
        devCard.tap()
        let status = app.staticTexts["leapStatus-2"]
        let actionButton = app.buttons["leapAction-2"]
        scrollTo(actionButton, in: app)
        XCTAssertTrue(actionButton.waitForExistence(timeout: 10), "R10: no leap 2 action")
        let before = status.label
        actionButton.tap()
        expectation(for: NSPredicate(format: "label != %@", before), evaluatedWith: status)
        waitForExpectations(timeout: 10)
    }
}
