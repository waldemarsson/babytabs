import XCTest

/// SWF-182: Welcome in the iPhone's language on a fresh install, Add your baby, and the baby's page in
/// Settings with and without a due date, in English, Swedish and Ultra-Dim.
@MainActor
final class WelcomeAndBabyScreenshots: LocalUITestCase {
    func testEnglish() { capture("en", iPhone: "(de)") }
    func testSwedish() { capture("sv", iPhone: "(de,'sv-FI')") }

    func testLongName() {
        let app = launch(
            locale: "sv", mode: .reset,
            extraArguments: ["-babytabs-caregiver-name", "Alex", "-babytabs-night-mode", "YES"])
        app.buttons["chooseStartButton"].tap()
        type("Freja Maximiliana Alexandra Wilhelmina\n", into: app.textFields["babyNameField"])
        shot(app, "ac7-night-add-baby-long-name-sv")
    }

    /// Freja was born 70 days ago: three months later is past the 60 days a due date may be off.
    func testDueDateError() {
        let app = launch(mode: .seedSample, extraArguments: ["-babytabs-night-mode", "NO"])
        openSettings(app)
        app.buttons["babyCard-Freja"].tap()
        app.buttons["addDueDateButton"].tap()
        app.datePickers["dueDatePicker"].buttons.firstMatch.tap()
        let next = app.buttons["Next Month"]
        XCTAssertTrue(next.waitForExistence(timeout: 10), "no calendar")
        for _ in 0..<3 { next.tap() }
        app.descendants(matching: .any).matching(NSPredicate(format: "label MATCHES '.*[^0-9]28([^0-9].*)?'"))
            .firstMatch.tap()
        app.navigationBars.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["fieldError"].waitForExistence(timeout: 10), "no due date error")
        XCTAssertFalse(app.buttons["saveBabyButton"].isEnabled, "Save enabled with an invalid due date")
        shot(app, "ac11-due-date-error-en")
    }

    /// `iPhone`: the language list, whose first match in the app is `locale`.
    private func capture(_ locale: String, iPhone: String) {
        let app = launch(
            locale: nil, mode: .reset, extraArguments: ["-AppleLanguages", iPhone, "-babytabs-night-mode", "NO"])
        let name = app.textFields["nameField"]
        XCTAssertTrue(name.waitForExistence(timeout: 15), "\(locale): no Welcome")
        XCTAssertEqual(app.buttons["continueButton"].label, locale == "sv" ? "Fortsätt" : "Continue")
        shot(app, "ac1-welcome-\(locale)")
        type("Alex", into: name)
        app.buttons["continueButton"].tap()

        let start = app.buttons["chooseStartButton"]
        XCTAssertTrue(start.waitForExistence(timeout: 15), "\(locale): no choice")
        start.tap()
        let babyName = app.textFields["babyNameField"]
        XCTAssertTrue(babyName.waitForExistence(timeout: 15), "\(locale): no Add your baby")
        shot(app, "ac6-add-baby-empty-\(locale)")
        type("Freja\n", into: babyName)
        app.buttons["addDueDateButton"].tap()
        XCTAssertTrue(app.buttons["removeDueDateButton"].waitForExistence(timeout: 10), "\(locale): no due date")
        shot(app, "ac7-add-baby-filled-\(locale)")
        app.buttons["addBabyButton"].tap()
        waitForHome(app)
        app.terminate()

        // The iPhone's other language changes nothing after Continue.
        for night in [false, true] {
            let prefix = night ? "ac13-night" : "ac9"
            let app = launch(
                locale: nil, mode: .keepStore,
                extraArguments: [
                    "-AppleLanguages", locale == "sv" ? "(en)" : "(sv)", "-babytabs-night-mode", night ? "YES" : "NO",
                ])
            waitForHome(app)
            openSettings(app)
            app.buttons["babyCard-Freja"].tap()
            XCTAssertTrue(app.buttons["removeDueDateButton"].waitForExistence(timeout: 10), "\(locale): no baby's page")
            XCTAssertEqual(
                app.buttons["removeBabyButton"].label, locale == "sv" ? "Ta bort Freja" : "Remove Freja",
                "AC2: the language changed")
            shot(app, "\(prefix)-baby-due-date-\(locale)")
            app.buttons["removeDueDateButton"].tap()
            XCTAssertTrue(app.buttons["addDueDateButton"].waitForExistence(timeout: 10), "\(locale): no Add")
            shot(app, "\(prefix)-baby-\(locale)")
            goBack(app)
            app.buttons["addBabyCard"].tap()
            XCTAssertTrue(app.textFields["babyNameField"].waitForExistence(timeout: 10), "\(locale): no Add baby")
            shot(app, "\(prefix.replacing("ac9", with: "ac12"))-settings-add-baby-\(locale)")
            app.terminate()
        }
    }
}
