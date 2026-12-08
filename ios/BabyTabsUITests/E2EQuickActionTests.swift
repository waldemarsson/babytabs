import XCTest

/// Direction D's Today (SWF-25) against the local backend: the quick-action bar and the density
/// floor. Two sign-ins per test: `ios/scripts/e2e-test.sh` runs this class on its own.
final class E2EQuickActionTests: E2ETestCase {
    // SWF-25 AC3: the bar — sleep and vitamin D in one tap (vitamin D then done), bottle and diaper
    // through their sheets, each new row on the timeline.
    func testQuickActionBar() async throws {
        let email = uniqueEmail("bar")
        let api = API(baseURL: apiURL)
        try await api.signUp(email: email, name: "Ann", test: self)
        try await api.createHousehold()
        _ = try await api.addBaby("Elsa")
        let app = launch()
        try signInToToday(app, email: email, baby: "Elsa")
        let bar = { (kind: String) in app.buttons["quickAction-\(kind)"] }
        XCTAssertTrue(bar("sleep").waitForExistence(timeout: 10), "no quick-action bar")
        shot(app, "bar-today")

        bar("sleep").tap()
        XCTAssertTrue(app.buttons["runningSleepRow"].waitForExistence(timeout: 10), "the bar didn't start a sleep")
        XCTAssertEqual(bar("sleep").value as? String, "Running")

        bar("vitaminD").tap()
        XCTAssertTrue(timelineRow(app, containing: "drops").waitForExistence(timeout: 10), "no vitamin D row")
        XCTAssertTrue(waitFor(bar("vitaminD"), "enabled == false"), "vitamin D still enabled after the dose")

        bar("bottle").tap()
        XCTAssertTrue(app.descendants(matching: .any)["logSheet"].waitForExistence(timeout: 10), "no bottle sheet")
        app.buttons["preset-120"].tap()
        shot(app, "sheet-bottle")
        app.buttons["saveButton"].tap()
        expectSaved(app, title: "Bottle logged", subtitle: "120 ml · just now", shot: "bar-bottle-saved")
        XCTAssertTrue(timelineRow(app, containing: "120 ml").waitForExistence(timeout: 10))

        bar("diaper").tap()
        XCTAssertTrue(app.buttons["diaper-pee-small"].waitForExistence(timeout: 10), "no diaper sheet")
        shot(app, "sheet-diaper")
        app.buttons["diaper-pee-small"].tap()
        expectSaved(app, title: "Diaper logged", subtitle: "Small Pee · just now", shot: "bar-diaper-saved")
        XCTAssertTrue(timelineRow(app, containing: "Small Pee").waitForExistence(timeout: 10))
        shot(app, "bar-after")
    }

    // SWF-25 AC2: on iPhone 17, without scrolling, the four cards, the summary, the development
    // line and at least six timeline rows show, and nothing is under the bar.
    func testDensityFloor() async throws {
        let email = uniqueEmail("density")
        let api = API(baseURL: apiURL)
        try await api.signUp(email: email, name: "Ann", test: self)
        try await api.createHousehold()
        let elsa = try await api.addBaby("Elsa", birthDate: API.stockholmDate(daysAgo: 30))
        try await api.setDevelopmentTracking(true)
        for amount in [60, 90, 120] { try await api.logBottle(babyId: elsa, amountMl: amount) }
        _ = try await api.logDiaper(babyId: elsa, pee: true, poop: false, size: "small")
        _ = try await api.logDiaper(babyId: elsa, pee: true, poop: true, size: "large")
        try await api.stopSleep(eventId: try await api.startSleep(babyId: elsa))
        try await api.logVitaminD(babyId: elsa)
        let app = launch()
        try signInToToday(app, email: email, baby: "Elsa")

        let bar = app.buttons["quickAction-sleep"]
        let rows = app.descendants(matching: .any).matching(identifier: "timelineRow")
        XCTAssertTrue(rows.element(boundBy: 5).waitForExistence(timeout: 15), "fewer than six rows")
        XCTAssertTrue(app.buttons["developmentCard"].waitForExistence(timeout: 10), "no development line")
        for id in ["tile-sleep", "tile-feed", "tile-diaper"] {
            XCTAssertTrue(app.buttons[id].isHittable, "\(id) not visible")
        }
        XCTAssertTrue(app.descendants(matching: .any)["tile-vitaminD"].isHittable, "tile-vitaminD not visible")
        XCTAssertTrue(app.descendants(matching: .any)["summaryCard"].isHittable, "no summary")
        let sixth = rows.element(boundBy: 5)
        XCTAssertTrue(sixth.isHittable, "6th row not visible")
        XCTAssertLessThanOrEqual(sixth.frame.maxY, bar.frame.minY, "6th row under the bar")
        shot(app, "today")

        // Scrolled to the end, the last row still ends above the bar.
        app.swipeUp()
        app.swipeUp()
        let last = rows.element(boundBy: rows.count - 1)
        XCTAssertTrue(last.isHittable)
        XCTAssertLessThanOrEqual(last.frame.maxY, bar.frame.minY, "last row under the bar")
        shot(app, "today-scrolled-end")
    }

    // MARK: Helpers

    private func timelineRow(_ app: XCUIApplication, containing text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'timelineRow' AND label CONTAINS %@", text)).firstMatch
    }

    private func expectSaved(_ app: XCUIApplication, title: String, subtitle: String, shot name: String) {
        let saved = app.staticTexts["savedTitle"]
        XCTAssertTrue(saved.waitForExistence(timeout: 10), "no Saved confirmation")
        shot(app, name)
        XCTAssertEqual(saved.label, title)
        XCTAssertEqual(app.staticTexts["savedSubtitle"].label, subtitle)
        XCTAssertTrue(saved.waitForNonExistence(timeout: 10), "sheet didn't close")
    }

    private func waitFor(_ element: XCUIElement, _ format: String) -> Bool {
        XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)], timeout: 10) == .completed
    }
}
