import XCTest

/// Charts and Log weight against the local backend (I7). Two sign-ins per test:
/// `ios/scripts/e2e-test.sh` runs this class on its own, a minute after `E2EEditTests`.
final class E2EChartsTests: E2ETestCase {
    // AC7, AC8
    func testEmptyStatesAndLogWeight() async throws {
        let email = uniqueEmail("charts")
        let api = API(baseURL: apiURL)
        try await api.signUp(email: email, name: "Ann", test: self)
        try await api.createHousehold()
        _ = try await api.addBaby("Elsa")
        let app = launch()
        try signInToToday(app, email: email, baby: "Elsa")

        // AC7: nothing logged on any tab.
        openCharts(app)
        XCTAssertTrue(app.descendants(matching: .any)["weightEmptyCard"].waitForExistence(timeout: 10), "no weight empty card")
        XCTAssertTrue(app.buttons["addWeightButton"].exists)
        shot(app, "ac7-weight-empty")
        app.buttons["chartsTab-breastfeeding"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["historyEmpty"].waitForExistence(timeout: 10), "no breastfeeding empty state")
        shot(app, "ac7-breastfeeding-empty")
        app.buttons["chartsTab-sleep"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["historyEmpty"].waitForExistence(timeout: 10), "no sleep empty state")
        shot(app, "ac7-sleep-empty")

        // SWF-27 AC5: a sheet over Charts; closing it saves nothing.
        app.buttons["chartsTab-weight"].tap()
        app.buttons["addWeightButton"].tap()
        let save = app.buttons["saveButton"]
        XCTAssertTrue(save.waitForExistence(timeout: 10), "no Log weight sheet")
        XCTAssertTrue(app.descendants(matching: .any)["logWeightSheet"].exists)
        type("4100", into: app.textFields["gramsField"])
        dismissSheet(app)
        XCTAssertTrue(save.waitForNonExistence(timeout: 10), "sheet still open")
        XCTAssertTrue(app.descendants(matching: .any)["weightEmptyCard"].waitForExistence(timeout: 10), "a weight was saved")

        // AC8: Save needs a positive whole number; the server's range comes back inline.
        app.buttons["addWeightButton"].tap()
        XCTAssertTrue(save.waitForExistence(timeout: 10), "no Log weight sheet")
        XCTAssertFalse(save.isEnabled, "Save enabled with no grams")
        let grams = app.textFields["gramsField"]
        type("0", into: grams)
        XCTAssertFalse(save.isEnabled, "Save enabled with 0")
        shot(app, "ac8-step1-form")
        grams.typeText(XCUIKeyboardKey.delete.rawValue + "50")
        XCTAssertTrue(save.isEnabled)
        save.tap()
        let error = app.staticTexts["errorMessage"]
        XCTAssertTrue(error.waitForExistence(timeout: 10), "no inline error for 50 g")
        XCTAssertEqual(error.label, "Enter a weight between 200 and 30 000 g.")
        shot(app, "ac8-step2-out-of-range")

        // Saving disabled the field, which dropped its focus.
        grams.tap()
        grams.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 2) + "4100")
        save.tap()
        let saved = app.staticTexts["savedTitle"]
        XCTAssertTrue(saved.waitForExistence(timeout: 10), "no Saved confirmation")
        XCTAssertEqual(saved.label, "Weight logged")
        XCTAssertEqual(app.staticTexts["savedSubtitle"].label, "4 100 g · just now")
        shot(app, "ac8-step3-saved")

        // The sheet closes by itself, onto Charts with the new weight in the chart and the list.
        XCTAssertTrue(saved.waitForNonExistence(timeout: 10), "sheet didn't close")
        XCTAssertTrue(app.buttons["chartsTab-weight"].exists, "left Charts")
        XCTAssertTrue(app.descendants(matching: .any)["weightChart"].waitForExistence(timeout: 10), "no chart after saving")
        let row = app.descendants(matching: .any)["weightRow"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertTrue(row.label.contains("4 100 g"), row.label)
        shot(app, "ac8-step4-list")
    }

    /// AC5, AC6, AC9: screenshots of an account seeded by `ios/scripts/seed-charts.sh`, for
    /// comparing with the PWA. Skips unless `BABYTABS_CHARTS_SEED_EMAIL` names that account.
    func testSeededCharts() async throws {
        guard let email = ProcessInfo.processInfo.environment["BABYTABS_CHARTS_SEED_EMAIL"] else {
            throw XCTSkip("Needs an account from ios/scripts/seed-charts.sh in BABYTABS_CHARTS_SEED_EMAIL")
        }
        var app = launch()
        try signInToToday(app, email: email, baby: "Elsa")
        openCharts(app)
        XCTAssertTrue(app.descendants(matching: .any)["weightChart"].waitForExistence(timeout: 10), "no weight chart")
        shot(app, "ac5-weight")
        app.swipeUp()
        shot(app, "ac5-weight-list")
        app.swipeDown()

        app.buttons["chartsTab-breastfeeding"].tap()
        let chart = app.descendants(matching: .any)["historyChart"]
        XCTAssertTrue(chart.waitForExistence(timeout: 10), "no breastfeeding chart")
        shot(app, "ac6-breastfeeding-30")
        chart.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)).tap()
        let detail = app.staticTexts["barDetail"]
        XCTAssertTrue(detail.waitForExistence(timeout: 5))
        XCTAssertTrue(detail.label.contains(":"), detail.label)
        shot(app, "ac6-breastfeeding-detail")

        app.buttons["chartsTab-sleep"].tap()
        XCTAssertTrue(chart.waitForExistence(timeout: 10), "no sleep chart")
        shot(app, "ac6-sleep-30")
        app.buttons["range-7"].tap()
        XCTAssertTrue(app.buttons["range-7"].waitForSelected(), "7 days not selected")
        XCTAssertTrue(chart.waitForExistence(timeout: 10))
        shot(app, "ac6-sleep-7")

        // AC9: the same account in Swedish.
        let api = API(baseURL: apiURL)
        try await api.signUp(email: email, name: "Ann", test: self)
        try await api.setLanguage("sv", name: "Ann")
        XCUIDevice.shared.press(.home)
        app.terminate()
        app = launch(locale: "sv", keepSession: true)
        waitForHome(app, baby: "Elsa")
        openCharts(app)
        XCTAssertTrue(app.descendants(matching: .any)["weightChart"].waitForExistence(timeout: 10))
        shot(app, "ac9-weight-sv")
        app.buttons["chartsTab-sleep"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["historyChart"].waitForExistence(timeout: 10))
        shot(app, "ac9-sleep-sv")
    }

    private func openCharts(_ app: XCUIApplication) {
        let button = app.buttons["trendsButton"]
        XCTAssertTrue(button.waitForExistence(timeout: 10), "no Charts button")
        button.tap()
        XCTAssertTrue(app.buttons["chartsTab-weight"].waitForExistence(timeout: 10), "no Charts screen")
    }
}

private extension XCUIElement {
    func waitForSelected(timeout: TimeInterval = 10) -> Bool {
        XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == true"), object: self)], timeout: timeout) == .completed
    }
}
