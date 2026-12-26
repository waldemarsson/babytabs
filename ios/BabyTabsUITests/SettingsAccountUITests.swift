import XCTest

/// R8: Settings home (SWF-183): your name and language survive a relaunch, babies are added and removed,
/// reminders (SWF-69) show their options only while on, Time zone survives the relaunch too (SWF-71), and
/// Night mode follows Freja's night window (SWF-114).
@MainActor
final class SettingsAccountUITests: LocalUITestCase {
    func testNameAndLanguageSurviveRelaunchAndBabiesAddRemove() {
        let app = launch(
            locale: "en", mode: .seedSample, extraArguments: ["-babytabs-fake-notification-auth", "granted"])
        waitForHome(app, baby: "Freja")

        XCTAssertEqual(app.buttons["accountButton"].label, "Settings", "R8: the button isn't read as Settings")
        openSettings(app)
        // SWF-114: Freja's night window 19:00–08:00 (checked after the relaunch, and on Night mode below).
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
        // SWF-183: the options come with the reminder.
        let vitaminDTime = app.datePickers["reminderVitaminDTime"]
        XCTAssertFalse(app.buttons["reminderNapLeadPicker"].exists, "R8 reminders: nap options while off")
        XCTAssertFalse(vitaminDTime.exists, "R8 reminders: vitamin D time while off")
        app.switches["reminderVitaminDToggle"].switches.firstMatch.tap()
        XCTAssertTrue(vitaminDTime.waitForExistence(timeout: 10), "R8 reminders: no vitamin D time while on")

        // SWF-71: Stockholm by default, and the text under the choices names the one in use.
        let zoneRow = app.buttons["settingsTimeZoneRow"]
        scrollTo(zoneRow, in: app)
        XCTAssertTrue(zoneRow.label.contains("Stockholm"), "T1: \(zoneRow.label)")
        zoneRow.tap()
        let footer = app.staticTexts["timeZoneFooter"]
        XCTAssertTrue(footer.waitForExistence(timeout: 10), "T1: no Time zone page")
        XCTAssertTrue(footer.label.contains("Stockholm"), "T1: \(footer.label)")
        app.buttons["timeZone-iPhone"].tap()
        expectation(for: NSPredicate(format: "label CONTAINS 'iPhone'"), evaluatedWith: footer)
        waitForExpectations(timeout: 10)
        goBack(app)

        // SWF-114: at night follows Freja's night window.
        let nightModeRow = app.buttons["settingsNightModeRow"]
        scrollTo(nightModeRow, in: app)
        nightModeRow.tap()
        let atNight = app.buttons["nightMode-atNight"]
        XCTAssertTrue(atNight.waitForExistence(timeout: 10), "N1: no Night mode page")
        let follows = app.switches["nightModeFollowsBaby"]
        XCTAssertFalse(follows.exists, "N1: hours while night mode is off")
        atNight.tap()
        XCTAssertTrue(follows.waitForExistence(timeout: 10), "N1: no hours at night")
        XCTAssertTrue(
            follows.label.contains("19:00 till 08:00"), "N1: night mode doesn't follow the window: \(follows.label)")

        // Relaunch without the -babytabs-locale override: Swedish, the new name and the switch persist.
        app.terminate()
        let relaunched = launch(locale: nil, mode: .keepStore, followsDeviceTimeZone: nil)
        waitForHome(relaunched, baby: "Freja")
        openSettings(relaunched)
        let accountRow = relaunched.buttons["settingsAccountRow"].label
        XCTAssertTrue(accountRow.contains("Sam"), "R8: name lost on relaunch: \(accountRow)")
        XCTAssertTrue(relaunched.navigationBars["Inställningar"].exists, "R8: language lost on relaunch")

        // Babies: Freja's window survived the relaunch; reset it. Then add Milo, then remove Milo.
        let addBabyCard = relaunched.buttons["addBabyCard"]
        XCTAssertTrue(addBabyCard.waitForExistence(timeout: 10), "R8: no Add baby")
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

        let relaunchedZone = relaunched.buttons["settingsTimeZoneRow"]
        scrollTo(relaunchedZone, in: relaunched)
        XCTAssertTrue(relaunchedZone.label.contains("Samma som iPhone"), "T1: time zone lost on relaunch")
        let relaunchedNightMode = relaunched.buttons["settingsNightModeRow"]
        XCTAssertTrue(relaunchedNightMode.label.contains("På natten"), "N2: night mode lost on relaunch")
        relaunchedNightMode.tap()
        let followsDefault = relaunched.switches["nightModeFollowsBaby"]
        XCTAssertTrue(followsDefault.waitForExistence(timeout: 10), "N2: no hours")
        XCTAssertTrue(followsDefault.label.contains("22:00 till 06:00"), "N2: night mode not back on the default")
    }

    /// Settings home (top) → Freja: picks the window from the menus and saves, back on Settings home.
    private func setNightWindow(_ app: XCUIApplication, start: String, end: String) {
        let freja = app.buttons["babyCard-Freja"]
        XCTAssertTrue(freja.waitForExistence(timeout: 10), "N1: no baby row")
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
        XCTAssertTrue(freja.waitForExistence(timeout: 10), "N1: save didn't return to Settings")
    }
}
