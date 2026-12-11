import XCTest

/// R8: Settings › Account (no email or log out; name and language survive a relaunch) and Babies
/// add and remove, and Settings home's Reminders section (SWF-69).
@MainActor
final class SettingsAccountUITests: LocalUITestCase {
    func testNameAndLanguageSurviveRelaunchAndBabiesAddRemove() {
        let app = launch(locale: "en", mode: .seedSample)
        waitForHome(app, baby: "Freja")

        openSettings(app)
        app.buttons["settingsAccountRow"].tap()
        XCTAssertTrue(app.textFields["accountNameField"].waitForExistence(timeout: 10), "R8: no account screen")
        XCTAssertFalse(app.staticTexts["accountEmail"].exists)
        XCTAssertFalse(app.buttons["logOutButton"].exists)
        clearAndType("Sam", into: app.textFields["accountNameField"])
        app.segmentedControls["accountLanguagePicker"].buttons["Svenska"].tap()
        app.buttons["saveAccountButton"].tap()
        goBack(app)

        // SWF-69: Settings home's Reminders section, every reminder off on a fresh install.
        for id in ["reminderNapToggle", "reminderBedtimeToggle", "reminderVitaminDToggle"] {
            let toggle = app.switches[id]
            scrollTo(toggle, in: app)
            XCTAssertEqual(toggle.value as? String, "0", "R8 reminders: \(id) missing or on")
        }
        XCTAssertTrue(app.segmentedControls["reminderNapLeadPicker"].exists, "R8 reminders: no nap lead picker")
        XCTAssertTrue(app.datePickers["reminderVitaminDTime"].exists, "R8 reminders: no vitamin D time row")

        // Relaunch without the -babytabs-locale override: Swedish and the new name persist.
        app.terminate()
        let relaunched = launch(locale: nil, mode: .keepStore)
        waitForHome(relaunched, baby: "Freja")
        openSettings(relaunched)
        XCTAssertEqual(relaunched.staticTexts["settingsIdentityName"].label, "Sam", "R8: name lost on relaunch")
        XCTAssertTrue(relaunched.navigationBars["Inställningar"].exists, "R8: language lost on relaunch")

        // Babies: add Milo, then remove Milo.
        relaunched.buttons["settingsBabiesRow"].tap()
        let addBabyCard = relaunched.buttons["addBabyCard"]
        XCTAssertTrue(addBabyCard.waitForExistence(timeout: 10), "R8: no babies screen")
        addBabyCard.tap()
        type("Milo\n", into: relaunched.textFields["babyNameField"])
        relaunched.buttons["saveBabyButton"].tap()
        let miloRow = relaunched.buttons["babyCard-Milo"]
        XCTAssertTrue(miloRow.waitForExistence(timeout: 10), "R8: Milo not added")
        miloRow.tap()
        let removeButton = relaunched.buttons["removeBabyButton"]
        scrollTo(removeButton, in: relaunched)
        removeButton.tap()
        relaunched.alerts.buttons["confirmRemoveBabyButton"].firstMatch.tap()
        XCTAssertTrue(relaunched.buttons["babyCard-Freja"].waitForExistence(timeout: 10))
        XCTAssertFalse(miloRow.exists, "R8: Milo not removed")
    }
}
