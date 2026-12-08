import XCTest

/// AC3: Charts (Weight, Sleep, Breastfeeding 7/30/90d) load from LocalStore and weight rows edit/delete.
@MainActor
final class ChartsUITests: LocalUITestCase {
    func testWeightChartEditDeleteAndHistoryTabs() {
        let app = launch(locale: "en", mode: .seedSample)
        waitForHome(app, baby: "Freja")

        app.buttons["trendsButton"].tap()
        let weightRows = app.buttons.matching(identifier: "weightRow")
        XCTAssertTrue(weightRows.firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(weightRows.count, 3)
        shot(app, "ac3-weight-list")

        // Tap newest weight row (5 200 g) to open Edit Weight sheet.
        weightRows.firstMatch.tap()
        let gramsField = app.textFields["gramsField"]
        XCTAssertTrue(gramsField.waitForExistence(timeout: 10))
        XCTAssertEqual(gramsField.value as? String, "5200")
        shot(app, "ac3-edit-weight")

        clearAndType("5350", into: gramsField)
        app.buttons["saveWeightButton"].tap()

        let updated = NSPredicate(format: "label CONTAINS %@", "5 350 g")
        expectation(for: updated, evaluatedWith: weightRows.firstMatch)
        waitForExpectations(timeout: 10)

        // Tap again and delete weight with confirmation.
        weightRows.firstMatch.tap()
        let deleteWeight = app.buttons["deleteWeightButton"]
        XCTAssertTrue(deleteWeight.waitForExistence(timeout: 10))
        deleteWeight.tap()
        app.alerts.buttons["confirmDeleteWeightButton"].firstMatch.tap()

        let countTwo = NSPredicate(format: "count == 2")
        expectation(for: countTwo, evaluatedWith: weightRows)
        waitForExpectations(timeout: 10)

        // Switch to Sleep & Breastfeeding tabs and exercise range picker.
        app.segmentedControls["chartsTabs"].buttons.element(boundBy: 1).tap()
        XCTAssertTrue(app.descendants(matching: .any)["historyChart"].waitForExistence(timeout: 10))
        app.segmentedControls["chartsTabs"].buttons.element(boundBy: 2).tap()
        XCTAssertTrue(app.descendants(matching: .any)["historyChart"].waitForExistence(timeout: 10))
    }
}
