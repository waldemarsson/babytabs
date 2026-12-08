import XCTest

/// AC4: Settings (Account name/language en<->sv + relaunch, Household prefs & delete, Babies CRUD)
/// and Development (leaps + weekly notes + mark cycling).
@MainActor
final class SettingsAndDevelopmentUITests: LocalUITestCase {
    func testSettingsAccountLanguageSwitchAndBabiesCRUD() {
        let app = launch(locale: "en", mode: .seedSample)
        waitForHome(app, baby: "Freja")

        openSettings(app)
        shot(app, "ac4-settings")

        // Account: no email, no log out; edit name + switch language to Swedish.
        app.buttons["settingsAccountRow"].tap()
        XCTAssertTrue(app.textFields["accountNameField"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["accountEmail"].exists)
        XCTAssertFalse(app.buttons["logOutButton"].exists)

        clearAndType("Sam", into: app.textFields["accountNameField"])
        app.segmentedControls["accountLanguagePicker"].buttons["Svenska"].tap()
        app.buttons["saveAccountButton"].tap()
        goBack(app)

        // Relaunch without -babytabs-locale override: Swedish + updated name persist.
        app.terminate()
        let relaunched = launch(locale: nil, mode: .keepStore)
        waitForHome(relaunched, baby: "Freja")
        openSettings(relaunched)
        XCTAssertEqual(relaunched.staticTexts["settingsIdentityName"].label, "Sam")
        XCTAssertTrue(relaunched.navigationBars["Inställningar"].exists)

        // Babies CRUD: add Milo, then remove Milo.
        relaunched.buttons["settingsBabiesRow"].tap()
        let addBabyCard = relaunched.buttons["addBabyCard"]
        XCTAssertTrue(addBabyCard.waitForExistence(timeout: 10))
        addBabyCard.tap()
        type("Milo\n", into: relaunched.textFields["babyNameField"])
        relaunched.buttons["saveBabyButton"].tap()

        let miloRow = relaunched.buttons["babyCard-Milo"]
        XCTAssertTrue(miloRow.waitForExistence(timeout: 10))
        miloRow.tap()
        let removeButton = relaunched.buttons["removeBabyButton"]
        scrollTo(removeButton, in: relaunched)
        removeButton.tap()
        relaunched.alerts.buttons["confirmRemoveBabyButton"].firstMatch.tap()
        XCTAssertTrue(relaunched.buttons["babyCard-Freja"].waitForExistence(timeout: 10))
        XCTAssertFalse(miloRow.exists)
    }

    func testSettingsHouseholdPreferencesAndDeleteHousehold() {
        let app = launch(locale: "en", mode: .seedSample)
        waitForHome(app, baby: "Freja")

        openSettings(app)
        app.buttons["settingsHouseholdRow"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["icloudSharingPlaceholder"].waitForExistence(timeout: 10))

        let sleepToggle = app.switches["trackSleepToggle"]
        XCTAssertTrue(sleepToggle.waitForExistence(timeout: 10))
        sleepToggle.switches.firstMatch.tap()

        let deleteHousehold = app.buttons["deleteHouseholdButton"]
        scrollTo(deleteHousehold, in: app)
        deleteHousehold.tap()
        app.alerts.buttons["confirmDeleteHouseholdButton"].firstMatch.tap()

        // Returns cleanly to Add Baby onboarding.
        XCTAssertTrue(app.textFields["babyNameField"].waitForExistence(timeout: 15))
    }

    func testDevelopmentScreenAndLeapMarkCycling() {
        let app = launch(locale: "en", mode: .seedSample)
        waitForHome(app, baby: "Freja")

        let devCard = app.buttons["developmentCard"]
        XCTAssertTrue(devCard.waitForExistence(timeout: 10))
        devCard.tap()

        let leapCard = app.descendants(matching: .any)["leapCard-2"]
        scrollTo(leapCard, in: app)
        XCTAssertTrue(leapCard.waitForExistence(timeout: 10))
        shot(app, "ac4-development")

        // Tap mark action on leap 2 to cycle status and verify it updates.
        let status = app.staticTexts["leapStatus-2"]
        let beforeStatus = status.label
        let actionButton = app.buttons["leapAction-2"]
        scrollTo(actionButton, in: app)
        XCTAssertTrue(actionButton.waitForExistence(timeout: 10))
        actionButton.tap()
        let changed = NSPredicate(format: "label != %@", beforeStatus)
        expectation(for: changed, evaluatedWith: status)
        waitForExpectations(timeout: 10)
    }
}
