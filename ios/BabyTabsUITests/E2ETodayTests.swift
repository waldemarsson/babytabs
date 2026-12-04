import XCTest

/// Today against the local backend (I3). One sign-in covers the day switch, the baby switch and
/// pull to refresh: request-code allows 5 per minute per IP, so `ios/scripts/e2e-test.sh` runs this
/// class on its own, a minute after `E2ETests`.
final class E2ETodayTests: E2ETestCase {
    // AC6, AC7, AC8, AC9
    func testDaysBabiesAndPullToRefresh() async throws {
        let email = uniqueEmail("today")
        let api = API(baseURL: apiURL)
        try await api.signUp(email: email, name: "Ann", test: self)
        try await api.createHousehold()
        let elsa = try await api.addBaby("Elsa")
        _ = try await api.addBaby("Maja")

        var app = launch(locale: "en")
        let before = requestCode(app, email: email)
        enterCode(app, try code(for: email, after: before))
        // The newest baby by default.
        waitForHome(app, baby: "Maja")

        // AC6: a baby with nothing logged.
        XCTAssertTrue(app.descendants(matching: .any)["emptyCard"].waitForExistence(timeout: 10))
        shot(app, "ac6-empty")

        // AC7: back to yesterday and forward again; forward is disabled on today.
        let dayLabel = app.staticTexts["dayLabel"]
        XCTAssertTrue(dayLabel.label.hasPrefix("Today, "), dayLabel.label)
        XCTAssertFalse(app.buttons["nextDayButton"].isEnabled)
        app.buttons["previousDayButton"].tap()
        XCTAssertTrue(app.staticTexts["emptyDayLine"].waitForExistence(timeout: 10))
        XCTAssertTrue(dayLabel.label.hasPrefix("Yesterday, "), dayLabel.label)
        XCTAssertEqual(app.staticTexts["emptyDayLine"].label, "Nothing logged this day")
        XCTAssertFalse(app.descendants(matching: .any)["tile-sleep"].exists, "tiles on a past day")
        XCTAssertTrue(app.buttons["nextDayButton"].isEnabled)
        shot(app, "ac7-past-day-empty")
        app.buttons["nextDayButton"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["emptyCard"].waitForExistence(timeout: 10))
        XCTAssertTrue(dayLabel.label.hasPrefix("Today, "), dayLabel.label)
        XCTAssertFalse(app.buttons["nextDayButton"].isEnabled)

        // AC8: switch to Elsa; the choice survives a relaunch.
        app.buttons["babyPicker"].tap()
        let option = app.buttons["babyOption-Elsa"].exists ? app.buttons["babyOption-Elsa"] : app.buttons["Elsa"]
        XCTAssertTrue(option.waitForExistence(timeout: 10))
        shot(app, "ac8-picker")
        option.tap()
        waitForHome(app, baby: "Elsa")
        XCUIDevice.shared.press(.home)
        app.terminate()
        app = launch(locale: "en", keepSession: true)
        waitForHome(app, baby: "Elsa")

        // AC9: an entry logged elsewhere appears after a pull.
        try await api.logBottle(babyId: elsa, amountMl: 135)
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "135 ml")).firstMatch
        XCTAssertFalse(row.exists)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        XCTAssertTrue(row.waitForExistence(timeout: 15), "no 135 ml row after pull to refresh")
        shot(app, "ac9-after-pull")
    }
}
