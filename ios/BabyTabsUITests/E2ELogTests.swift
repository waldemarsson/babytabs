import XCTest

/// Bottle, diaper and vitamin D logging against the local backend (I4). Two sign-ins per test:
/// `ios/scripts/e2e-test.sh` runs this class on its own, a minute after `E2ESleepTests`.
final class E2ELogTests: E2ETestCase {
    // AC4, AC5, AC8
    func testBottleAndDiaper() async throws {
        let email = uniqueEmail("log")
        let api = API(baseURL: apiURL)
        try await api.signUp(email: email, name: "Ann", test: self)
        try await api.createHousehold()
        _ = try await api.addBaby("Elsa")
        var app = launch()
        try signInToToday(app, email: email, baby: "Elsa")

        // AC4: Save needs a positive whole amount. The Feed card's sheet leads to the bottle form.
        openBottle(app, fromFeedCard: true)
        let save = app.buttons["saveButton"]
        XCTAssertFalse(save.isEnabled, "Save enabled with no amount")
        shot(app, "ac4-bottle-screen")
        app.buttons["customAmountButton"].tap()
        let custom = app.textFields["customAmountField"]
        XCTAssertTrue(custom.waitForExistence(timeout: 5))
        XCTAssertFalse(save.isEnabled, "Save enabled with an empty custom field")
        custom.tap()
        custom.typeText("0")
        XCTAssertFalse(save.isEnabled, "Save enabled with 0")
        shot(app, "ac4-save-disabled-zero")

        // A preset.
        app.buttons["preset-90"].tap()
        XCTAssertTrue(save.isEnabled)
        save.tap()
        expectSaved(app, title: "Bottle logged", subtitle: "90 ml · just now", shot: "ac4-saved-90")
        // The Feed tile names the method (I3); the amount is on the timeline.
        XCTAssertTrue(waitForLabel(app.buttons["tile-feed"], containing: "Bottle"), app.buttons["tile-feed"].label)
        XCTAssertTrue(row(app, containing: "90 ml").waitForExistence(timeout: 10))
        shot(app, "ac4-today-90")

        // A custom amount, from the bar's Bottle button.
        openBottle(app, fromFeedCard: false)
        app.buttons["customAmountButton"].tap()
        custom.tap()
        custom.typeText("135")
        shot(app, "ac4-custom-135")
        save.tap()
        expectSaved(app, title: "Bottle logged", subtitle: "135 ml · just now", shot: "ac4-saved-135")
        // The Feed tile names the method (I3); the amount is on the timeline.
        XCTAssertTrue(waitForLabel(app.buttons["tile-feed"], containing: "Bottle"), app.buttons["tile-feed"].label)
        XCTAssertTrue(row(app, containing: "135 ml").waitForExistence(timeout: 10))
        shot(app, "ac4-today-135")

        // AC5: with a note (from the card), then empty (from the bar).
        app.buttons["tile-diaper"].tap()
        XCTAssertTrue(app.buttons["addNoteButton"].waitForExistence(timeout: 10))
        app.buttons["addNoteButton"].tap()
        type("test note", into: app.textFields["noteField"])
        shot(app, "ac5-diaper-with-note")
        app.buttons["diaper-poop-large"].tap()
        expectSaved(app, title: "Diaper logged", subtitle: "Large Poop · just now", shot: "ac5-saved-poop")
        XCTAssertTrue(waitForLabel(app.buttons["tile-diaper"], containing: "Large Poop"), app.buttons["tile-diaper"].label)
        app.buttons["quickAction-diaper"].tap()
        XCTAssertTrue(app.buttons["diaper-empty-none"].waitForExistence(timeout: 10))
        app.buttons["diaper-empty-none"].tap()
        expectSaved(app, title: "Diaper logged", subtitle: "Empty · just now", shot: "ac5-saved-empty")
        XCTAssertTrue(waitForLabel(app.buttons["tile-diaper"], containing: "Empty"), app.buttons["tile-diaper"].label)
        XCTAssertTrue(row(app, containing: "Large Poop").waitForExistence(timeout: 10))
        shot(app, "ac5-today")

        // AC8: the bottle screen in Swedish.
        try await api.setLanguage("sv", name: "Ann")
        XCUIDevice.shared.press(.home)
        app.terminate()
        app = launch(locale: "sv", keepSession: true)
        waitForHome(app, baby: "Elsa")
        openBottle(app, fromFeedCard: false)
        app.buttons["preset-60"].tap()
        XCTAssertTrue(app.buttons["preset-60"].isSelected)
        shot(app, "ac8-bottle-sv")
        XCTAssertTrue(app.staticTexts["Logga flaska"].exists)
    }

    // AC6
    func testVitaminDWarningAndDose() async throws {
        let email = uniqueEmail("vitd")
        let api = API(baseURL: apiURL)
        try await api.signUp(email: email, name: "Ann", test: self)
        try await api.createHousehold()
        _ = try await api.addBaby("Elsa")
        try await api.setPreferences(vitaminDWarningHour: 0)
        let app = launch()
        try signInToToday(app, email: email, baby: "Elsa")

        let tile = app.buttons["tile-vitaminD"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        XCTAssertTrue(tile.label.contains("Not given"), tile.label)
        let warningIcon = app.images["exclamationmark.triangle.fill"]
        XCTAssertTrue(warningIcon.exists, "no warning skin")
        shot(app, "ac6-warning")
        tile.tap()
        let taken = app.descendants(matching: .any)["tile-vitaminD"]
        XCTAssertTrue(waitForLabel(taken, containing: "Ann"), taken.label)
        XCTAssertFalse(app.buttons["tile-vitaminD"].exists, "taken tile still tappable")
        XCTAssertFalse(warningIcon.exists, "warning still shown")
        XCTAssertFalse(app.staticTexts["errorMessage"].exists)
        // The bar's button shows it as done.
        XCTAssertFalse(app.buttons["quickAction-vitaminD"].isEnabled, "bar still offers vitamin D")
        shot(app, "ac6-taken")
    }

    // MARK: Helpers

    private func openBottle(_ app: XCUIApplication, fromFeedCard: Bool) {
        if fromFeedCard {
            app.buttons["tile-feed"].tap()
            let option = app.buttons["bottleOption"]
            XCTAssertTrue(option.waitForExistence(timeout: 10), "no feed sheet")
            option.tap()
        } else {
            app.buttons["quickAction-bottle"].tap()
        }
        XCTAssertTrue(app.buttons["saveButton"].waitForExistence(timeout: 10), "no bottle sheet")
    }

    private func expectSaved(_ app: XCUIApplication, title: String, subtitle: String, shot name: String) {
        let saved = app.staticTexts["savedTitle"]
        XCTAssertTrue(saved.waitForExistence(timeout: 10), "no Saved confirmation")
        shot(app, name)
        XCTAssertEqual(saved.label, title)
        XCTAssertEqual(app.staticTexts["savedSubtitle"].label, subtitle)
        // The sheet closes by itself.
        XCTAssertTrue(saved.waitForNonExistence(timeout: 10), "sheet didn't close")
        XCTAssertTrue(app.buttons["tile-feed"].waitForExistence(timeout: 10), "didn't return to Today")
    }

    private func row(_ app: XCUIApplication, containing text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'timelineRow' AND label CONTAINS %@", text)).firstMatch
    }

    private func waitForLabel(_ element: XCUIElement, containing text: String) -> Bool {
        let predicate = NSPredicate(format: "label CONTAINS %@", text)
        return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: element)], timeout: 10) == .completed
    }
}
