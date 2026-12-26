import XCTest

/// R9: Settings › Household: sync off on this iPhone, what we track and the nap prediction switch
/// reaching Today, and deleting the household.
@MainActor
final class SettingsHouseholdUITests: LocalUITestCase {
    func testSyncTrackingNapPredictionAndDeleteHousehold() {
        let app = launch(sleep: "awake", at: "10:30")
        sleepColumns(app, contain: "Next nap")

        openSettings(app)
        app.buttons["settingsHouseholdRow"].tap()
        let syncStatus = app.descendants(matching: .any)["syncStatusRow"]
        XCTAssertTrue(syncStatus.waitForExistence(timeout: 10), "R9: no sync row")
        XCTAssertTrue(syncStatus.label.contains("Off on this iPhone"), syncStatus.label)
        // Sync is off for UI tests, so inviting is shown but unavailable.
        let invite = app.buttons["inviteCaregiversButton"]
        XCTAssertTrue(invite.exists)
        XCTAssertFalse(invite.isEnabled)

        for toggle in ["trackFeedToggle", "trackDiaperToggle", "trackVitaminDToggle", "napPredictionToggle"] {
            setOff(toggle, in: app)
        }
        goBack(app)
        goBack(app)

        // Today: only the Sleep card is left, without its track.
        _ = sleepCard(app)
        expectation(
            for: NSPredicate(format: "exists == false"), evaluatedWith: app.descendants(matching: .any)["status-feed"])
        waitForExpectations(timeout: 10)
        XCTAssertFalse(app.descendants(matching: .any)["status-diaper"].exists, "R9: diaper row still shown")
        XCTAssertFalse(app.descendants(matching: .any)["status-vitaminD"].exists, "R9: vitamin D row still shown")
        XCTAssertFalse(app.descendants(matching: .any)["sleepTrack"].exists, "R9: track shown without a prediction")
        XCTAssertTrue(app.descendants(matching: .any)["sleepCardStats"].exists, "R9: Sleep card lost its stats")
        // SWF-175 AC6: the bar closes up around Sleep, and Room stays beside it.
        for kind in ["feed", "diaper", "vitaminD"] {
            XCTAssertFalse(app.buttons["quickAction-\(kind)"].exists, "R9: \(kind) is still on the bar")
        }
        XCTAssertTrue(app.buttons["quickAction-sleep"].exists, "R9: Sleep left the bar")
        XCTAssertTrue(app.buttons["roomButton"].isHittable, "R9: no Room without the other buttons")

        // Not tracking sleep disables the nap prediction switch (SWF-59: disabled, not hidden).
        openSettings(app)
        app.buttons["settingsHouseholdRow"].tap()
        setOff("trackSleepToggle", in: app)
        let napPrediction = app.switches["napPredictionToggle"]
        scrollTo(napPrediction, in: app)
        XCTAssertTrue(napPrediction.exists, "R9: nap prediction switch hidden")
        XCTAssertFalse(napPrediction.isEnabled, "R9: nap prediction switch enabled without sleep")

        // The owner is warned that shared caregivers lose access too; then back to Add Baby.
        let deleteHousehold = app.buttons["deleteHouseholdButton"]
        scrollTo(deleteHousehold, in: app)
        deleteHousehold.tap()
        let warning = app.alerts.firstMatch
        XCTAssertTrue(warning.waitForExistence(timeout: 5), "R9: no delete warning")
        XCTAssertTrue(warning.label.contains("loses access immediately"), warning.label)
        app.alerts.buttons["confirmDeleteHouseholdButton"].firstMatch.tap()
        XCTAssertTrue(app.textFields["babyNameField"].waitForExistence(timeout: 15), "R9: not back on Add Baby")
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
