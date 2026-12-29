import XCTest

/// R9: Settings › Caregivers: only you with sync off on this iPhone, and deleting the household. Settings ›
/// What we track: its switches reach Today and the reminders.
@MainActor
final class SettingsHouseholdUITests: LocalUITestCase {
    func testSyncTrackingNapPredictionAndDeleteHousehold() {
        let app = launch(sleep: "awake", at: "10:30")
        sleepColumns(app, contain: "Next nap")

        openSettings(app)
        app.buttons["settingsCaregiversRow"].tap()
        let syncStatus = app.descendants(matching: .any)["syncStatusRow"]
        XCTAssertTrue(syncStatus.waitForExistence(timeout: 10), "R9: no sync row")
        XCTAssertTrue(syncStatus.label.contains("Off on this iPhone"), syncStatus.label)
        // Sync is off for UI tests, so inviting is shown but unavailable.
        let invite = app.buttons["inviteCaregiversButton"]
        XCTAssertTrue(invite.exists)
        XCTAssertFalse(invite.isEnabled)
        let caregivers = app.descendants(matching: .any).matching(identifier: "caregiverRow")
        XCTAssertEqual(caregivers.allElementsBoundByIndex.map(\.label), ["Alex, You"], "R9: not only you")
        goBack(app)

        app.buttons["settingsTrackingRow"].tap()

        // SWF-220: the feed types follow Feed, the last one stays on, and the Feed sheet has only those on.
        setOff("feedTypeToggle-bottle", in: app)
        setOff("feedTypeToggle-solids", in: app)
        let breast = app.switches["feedTypeToggle-breast"]
        expectation(for: NSPredicate(format: "isEnabled == false"), evaluatedWith: breast)
        waitForExpectations(timeout: 10)
        XCTAssertTrue(breast.label.contains("At least one stays on"), "SWF-220: no reason: \(breast.label)")
        goBack(app)
        goBack(app)
        app.buttons["quickAction-feed"].tap()
        XCTAssertTrue(app.buttons["startLeftButton"].waitForExistence(timeout: 10), "SWF-220: no feed sheet")
        for id in ["preset-90", "solids-large", "logTimeRow"] {
            XCTAssertFalse(app.buttons[id].exists, "SWF-220: \(id) with only Breastfeeding on")
        }
        dismissSheet(app)
        openSettings(app)
        app.buttons["settingsTrackingRow"].tap()

        for toggle in ["trackFeedToggle", "trackDiaperToggle", "trackVitaminDToggle", "napPredictionToggle"] {
            setOff(toggle, in: app)
        }
        goBack(app)
        goBack(app)

        // Today: only the Sleep card is left.
        _ = sleepCard(app)
        expectation(
            for: NSPredicate(format: "exists == false"), evaluatedWith: app.descendants(matching: .any)["status-feed"])
        waitForExpectations(timeout: 10)
        XCTAssertFalse(app.descendants(matching: .any)["status-diaper"].exists, "R9: diaper row still shown")
        XCTAssertFalse(app.descendants(matching: .any)["status-vitaminD"].exists, "R9: vitamin D row still shown")
        XCTAssertTrue(app.descendants(matching: .any)["sleepCardStats"].exists, "R9: Sleep card lost its stats")
        // SWF-175 AC6: the bar closes up around Sleep, and Room stays beside it.
        for kind in ["feed", "diaper", "vitaminD"] {
            XCTAssertFalse(app.buttons["quickAction-\(kind)"].exists, "R9: \(kind) is still on the bar")
        }
        XCTAssertTrue(app.buttons["quickAction-sleep"].exists, "R9: Sleep left the bar")
        XCTAssertTrue(app.buttons["roomButton"].isHittable, "R9: no Room without the other buttons")

        // Not tracking sleep hides Nap times, and the nap reminder says what it needs (SWF-183).
        openSettings(app)
        app.buttons["settingsTrackingRow"].tap()
        XCTAssertTrue(app.switches["napPredictionToggle"].waitForExistence(timeout: 10), "R9: no Nap times")
        XCTAssertFalse(breast.exists, "SWF-220: feed types while Feed is off")
        setOff("trackSleepToggle", in: app)
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: app.switches["napPredictionToggle"])
        waitForExpectations(timeout: 10)
        goBack(app)
        let napReminder = app.switches["reminderNapToggle"]
        scrollTo(napReminder, in: app)
        XCTAssertFalse(napReminder.isEnabled, "R9: nap reminder enabled without sleep")
        XCTAssertTrue(napReminder.label.contains("Needs Sleep and Nap times"), "R9: \(napReminder.label)")
        let caregiversRow = app.buttons["settingsCaregiversRow"]
        scrollTo(caregiversRow, in: app)
        caregiversRow.tap()

        // The owner is warned that shared caregivers lose access too; then back to join or start (SWF-198).
        let deleteHousehold = app.buttons["deleteHouseholdButton"]
        scrollTo(deleteHousehold, in: app)
        deleteHousehold.tap()
        let warning = app.alerts.firstMatch
        XCTAssertTrue(warning.waitForExistence(timeout: 5), "R9: no delete warning")
        XCTAssertTrue(warning.label.contains("loses access immediately"), warning.label)
        app.alerts.buttons["confirmDeleteHouseholdButton"].firstMatch.tap()
        XCTAssertTrue(app.buttons["chooseStartButton"].waitForExistence(timeout: 15), "R9: not back on the choice")
    }

    private func setOff(_ toggle: String, in app: XCUIApplication) {
        let control = app.switches[toggle]
        scrollTo(control, in: app)
        XCTAssertTrue(control.exists, "R9: no \(toggle)")
        let knob = control.switches.firstMatch
        expectation(for: NSPredicate(format: "isEnabled == true AND hittable == true"), evaluatedWith: knob)
        // CI runners took 5–7 s per query here, so 10 s timed out after one check (runs 48785690921,
        // 48891655855).
        waitForExpectations(timeout: 30)
        knob.tap()
        // CI runners sometimes drop a tap on a switch (it stays on for good): tap once more. Saving
        // is synchronous, so a tap that landed has flipped it well within the short wait.
        let off = NSPredicate(format: "value == '0'")
        if XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: off, object: control)], timeout: 3) != .completed {
            knob.tap()
        }
        expectation(for: off, evaluatedWith: control)
        waitForExpectations(timeout: 10)
    }
}
