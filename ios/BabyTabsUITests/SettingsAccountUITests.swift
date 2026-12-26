import XCTest

/// R8: Settings › Account (no email or log out; name and language survive a relaunch) and Babies
/// add and remove, Settings home's Reminders section (SWF-69) and "Follow device timezone", which
/// survives the relaunch too (SWF-71), and Freja's night window, which Ultra-Dim follows (SWF-114).
@MainActor
final class SettingsAccountUITests: LocalUITestCase {
    func testNameAndLanguageSurviveRelaunchAndBabiesAddRemove() {
        let app = launch(locale: "en", mode: .seedSample)
        waitForHome(app, baby: "Freja")

        openSettings(app)
        // SWF-114: Freja's night window 19:00–08:00 (checked after the relaunch, and on Ultra-Dim below).
        setNightWindow(app, start: "19:00", end: "08:00")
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

        // SWF-71: off by default with the Stockholm footer; on, the footer names this iPhone's zone.
        let zoneToggle = app.switches["followDeviceTimeZoneToggle"]
        scrollTo(zoneToggle, in: app)
        XCTAssertEqual(zoneToggle.value as? String, "0", "T1: timezone switch missing or on")
        let footer = app.staticTexts["timeZoneFooter"]
        XCTAssertTrue(footer.label.contains("Stockholm"), "T1: \(footer.label)")
        zoneToggle.switches.firstMatch.tap()
        expectation(for: NSPredicate(format: "value == '1'"), evaluatedWith: zoneToggle)
        waitForExpectations(timeout: 10)
        XCTAssertTrue(footer.label.contains("iPhone"), "T1: footer didn't follow: \(footer.label)")

        // SWF-114: Ultra-Dim's schedule follows Freja's night window.
        let schedule = app.switches["nightModeScheduleToggle"]
        scrollTo(schedule, in: app)
        schedule.switches.firstMatch.tap()
        let follows = app.descendants(matching: .any)["nightModeFollowsBaby"]
        scrollTo(follows, in: app)
        XCTAssertTrue(
            follows.label.contains("19:00–08:00"), "N1: Ultra-Dim doesn't follow the window: \(follows.label)")

        // Relaunch without the -babytabs-locale override: Swedish, the new name and the switch persist.
        app.terminate()
        let relaunched = launch(locale: nil, mode: .keepStore, followsDeviceTimeZone: nil)
        waitForHome(relaunched, baby: "Freja")
        openSettings(relaunched)
        XCTAssertEqual(relaunched.staticTexts["settingsIdentityName"].label, "Sam", "R8: name lost on relaunch")
        XCTAssertTrue(relaunched.navigationBars["Inställningar"].exists, "R8: language lost on relaunch")

        // Babies: Freja's window survived the relaunch; reset it. Then add Milo, then remove Milo.
        relaunched.buttons["settingsBabiesRow"].tap()
        let addBabyCard = relaunched.buttons["addBabyCard"]
        XCTAssertTrue(addBabyCard.waitForExistence(timeout: 10), "R8: no babies screen")
        relaunched.buttons["babyCard-Freja"].tap()
        let start = relaunched.buttons["nightWindowStart"]
        scrollTo(start, in: relaunched)
        XCTAssertTrue(start.label.contains("19:00"), "N2: night window lost on relaunch: \(start.label)")
        let reset = relaunched.buttons["nightWindowReset"]
        scrollTo(reset, in: relaunched)
        reset.tap()
        XCTAssertTrue(start.label.contains("22:00"), "N2: reset didn't restore 22:00: \(start.label)")
        relaunched.buttons["saveBabyButton"].tap()
        XCTAssertTrue(addBabyCard.waitForExistence(timeout: 10), "N2: reset not saved")
        addBabyCard.tap()
        type("Milo\n", into: relaunched.textFields["babyNameField"])
        XCTAssertFalse(relaunched.buttons["removeBabyButton"].exists, "R8: Remove on Add baby")
        // SWF-182: the color and an optional due date are chosen here.
        relaunched.buttons["swatch-peach"].tap()
        relaunched.buttons["addDueDateButton"].tap()
        XCTAssertTrue(relaunched.datePickers["dueDatePicker"].waitForExistence(timeout: 10), "R8: no due date")
        relaunched.buttons["saveBabyButton"].tap()
        let miloRow = relaunched.buttons["babyCard-Milo"]
        XCTAssertTrue(miloRow.waitForExistence(timeout: 10), "R8: Milo not added")
        miloRow.tap()
        XCTAssertTrue(relaunched.navigationBars["Milo"].waitForExistence(timeout: 10), "R8: page not named Milo")
        XCTAssertTrue(relaunched.buttons["swatch-peach"].isSelected, "R8: color not saved")
        relaunched.buttons["removeDueDateButton"].tap()
        XCTAssertTrue(relaunched.buttons["addDueDateButton"].waitForExistence(timeout: 10), "R8: due date not removed")
        let removeButton = relaunched.buttons["removeBabyButton"]
        scrollTo(removeButton, in: relaunched)
        XCTAssertEqual(removeButton.label, "Ta bort Milo", "R8: Remove doesn't name the baby")
        removeButton.tap()
        relaunched.alerts.buttons["confirmRemoveBabyButton"].firstMatch.tap()
        XCTAssertTrue(relaunched.buttons["babyCard-Freja"].waitForExistence(timeout: 10))
        XCTAssertFalse(miloRow.exists, "R8: Milo not removed")

        goBack(relaunched)
        let relaunchedZone = relaunched.switches["followDeviceTimeZoneToggle"]
        scrollTo(relaunchedZone, in: relaunched)
        XCTAssertEqual(relaunchedZone.value as? String, "1", "T1: timezone switch lost on relaunch")
        XCTAssertTrue(relaunched.staticTexts["timeZoneFooter"].label.contains("tidszon"), "T1: footer not following")
        let followsDefault = relaunched.descendants(matching: .any)["nightModeFollowsBaby"]
        scrollTo(followsDefault, in: relaunched)
        XCTAssertTrue(followsDefault.label.contains("22:00–06:00"), "N2: Ultra-Dim not back on the default")
    }

    /// Settings home (top) → Babies → Freja: picks the window from the menus and saves, back on Settings home.
    private func setNightWindow(_ app: XCUIApplication, start: String, end: String) {
        app.buttons["settingsBabiesRow"].tap()
        let freja = app.buttons["babyCard-Freja"]
        XCTAssertTrue(freja.waitForExistence(timeout: 10), "N1: no babies screen")
        freja.tap()
        // A menu at the screen's bottom edge doesn't open.
        XCTAssertTrue(app.buttons["nightWindowStart"].waitForExistence(timeout: 10), "N1: no Night section")
        app.swipeUp()
        for (id, time) in [("nightWindowStart", start), ("nightWindowEnd", end)] {
            let picker = app.buttons[id]
            picker.tap()
            let option = app.buttons[time].firstMatch
            // A long menu shows its first items; later times are further down.
            XCTAssertTrue(option.waitForExistence(timeout: 10), "N1: no \(time) in \(id)")
            option.tap()
            XCTAssertTrue(picker.label.contains(time), "N1: \(id) shows \(picker.label)")
        }
        app.buttons["saveBabyButton"].tap()
        XCTAssertTrue(freja.waitForExistence(timeout: 10), "N1: save didn't return to Babies")
        goBack(app)
    }
}
