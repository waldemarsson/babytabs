import XCTest

/// R7: weight rows edit and delete on Trends, and the Sleep and Breastfeeding charts render;
/// R10: the Development screen's leap action changes the leap's status.
@MainActor
final class ChartsAndDevelopmentUITests: LocalUITestCase {
    func testWeightEditDeleteHistoryTabsAndLeapMark() {
        let app = launch(locale: "en", mode: .seedSample)
        waitForHome(app, baby: "Freja")

        app.buttons["trendsButton"].tap()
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

        // Sleep and Breastfeeding tabs.
        app.segmentedControls["chartsTabs"].buttons.element(boundBy: 1).tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["historyChart"].waitForExistence(timeout: 10), "R7: no sleep chart")
        app.segmentedControls["chartsTabs"].buttons.element(boundBy: 2).tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["historyChart"].waitForExistence(timeout: 10), "R7: no breastfeeding chart")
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
