import XCTest

/// AC2: All tracking flows work 100% offline — Sleep, Breastfeed, Bottle, Diaper, Vitamin D
/// (including "Missed yesterday" note), Quick Actions, and timeline event edit/delete.
@MainActor
final class TrackingUITests: LocalUITestCase {
    func testVitaminDMissedYesterdayAndOneTapLog() {
        let app = launch(locale: "en", mode: .seedSample)
        waitForHome(app, baby: "Freja")

        let vitDTile = app.buttons["tile-vitaminD"]
        XCTAssertTrue(vitDTile.waitForExistence(timeout: 10))
        XCTAssertTrue(vitDTile.label.contains("Missed yesterday"), "expected Missed yesterday note, got: \(vitDTile.label)")
        shot(app, "ac2-today-missed-vitamind")

        vitDTile.tap()
        let givenTile = app.descendants(matching: .any)["tile-vitaminD"]
        let taken = NSPredicate(format: "label CONTAINS %@", "Alex")
        expectation(for: taken, evaluatedWith: givenTile)
        waitForExpectations(timeout: 10)
        XCTAssertFalse(givenTile.label.contains("Missed yesterday"))
    }

    /// SWF-55: the quick-action bar marks a running sleep or breastfeed (tinted backdrop) and keeps
    /// vitamin D's checkmark; VoiceOver reads "Running" only while the session runs.
    func testQuickActionBarMarksRunningSessions() {
        let app = launch(locale: "en", mode: .seedSample)
        waitForHome(app, baby: "Freja")
        let sleep = app.buttons["quickAction-sleep"]
        XCTAssertTrue(sleep.waitForExistence(timeout: 10))
        XCTAssertEqual(sleep.value as? String ?? "", "")
        shot(app, "ac3-idle-bar")

        sleep.tap()
        expectation(for: NSPredicate(format: "value == %@", "Running"), evaluatedWith: sleep)
        waitForExpectations(timeout: 10)
        shot(app, "ac1-sleep-running")

        app.buttons["tile-vitaminD"].tap()
        let vitaminD = app.buttons["quickAction-vitaminD"]
        expectation(for: NSPredicate(format: "value == %@", "Given today"), evaluatedWith: vitaminD)
        waitForExpectations(timeout: 10)
        shot(app, "ac4-sleep-running-vitamind-given")

        app.buttons["quickAction-breastfeed"].tap()
        let startLeft = app.buttons["startLeftButton"]
        XCTAssertTrue(startLeft.waitForExistence(timeout: 10))
        startLeft.tap()
        XCTAssertTrue(app.buttons["switchSideButton"].waitForExistence(timeout: 10))
        dismissSheet(app)
        let feed = app.buttons["quickAction-breastfeed"]
        expectation(for: NSPredicate(format: "value == %@ AND hittable == true", "Running"), evaluatedWith: feed)
        waitForExpectations(timeout: 10)
        shot(app, "ac2-breastfeed-and-sleep-running")

        app.buttons["runningSleepRow"].tap()
        let stop = app.buttons["stopSleepButton"]
        XCTAssertTrue(stop.waitForExistence(timeout: 10))
        stop.tap()
        expectation(for: NSPredicate(format: "value == %@", ""), evaluatedWith: sleep)
        waitForExpectations(timeout: 10)
    }

    func testSleepStartSurvivesRelaunchAndStops() {
        let app = launch(locale: "en", mode: .seedEmptyBaby)
        waitForHome(app, baby: "Freja")

        app.buttons["tile-sleep"].tap()
        let runningRow = app.buttons["runningSleepRow"]
        XCTAssertTrue(runningRow.waitForExistence(timeout: 10), "sleep did not start")

        // Kill and relaunch: running sleep survives via SwiftData.
        app.terminate()
        let relaunched = launch(locale: "en", mode: .keepStore)
        waitForHome(relaunched, baby: "Freja")
        XCTAssertTrue(relaunched.buttons["runningSleepRow"].waitForExistence(timeout: 10), "running sleep lost on relaunch")

        relaunched.buttons["runningSleepRow"].tap()
        let stopButton = relaunched.buttons["stopSleepButton"]
        XCTAssertTrue(stopButton.waitForExistence(timeout: 10))
        stopButton.tap()

        // Returns to Today with a completed sleep in the timeline.
        XCTAssertTrue(relaunched.buttons["timelineRow"].waitForExistence(timeout: 10))
    }

    func testBreastfeedStartSwitchPauseResumeSurvivesRelaunchAndFinishes() {
        let app = launch(locale: "en", mode: .seedEmptyBaby)
        waitForHome(app, baby: "Freja")

        app.buttons["quickAction-breastfeed"].tap()
        let startLeft = app.buttons["startLeftButton"]
        XCTAssertTrue(startLeft.waitForExistence(timeout: 10))
        startLeft.tap()

        let switchButton = app.buttons["switchSideButton"]
        XCTAssertTrue(switchButton.waitForExistence(timeout: 10))
        shot(app, "ac2-running-breastfeed")

        switchButton.tap()
        let pauseButton = app.buttons["pauseButton"]
        XCTAssertTrue(pauseButton.waitForExistence(timeout: 10))
        pauseButton.tap()

        let resumeButton = app.buttons["resumeButton"]
        XCTAssertTrue(resumeButton.waitForExistence(timeout: 10))
        resumeButton.tap()
        XCTAssertTrue(app.buttons["pauseButton"].waitForExistence(timeout: 10))

        // Kill and relaunch: running breastfeed survives.
        app.terminate()
        let relaunched = launch(locale: "en", mode: .keepStore)
        waitForHome(relaunched, baby: "Freja")
        let runningRow = relaunched.buttons["runningBreastfeedRow"]
        XCTAssertTrue(runningRow.waitForExistence(timeout: 10), "running breastfeed lost on relaunch")

        runningRow.tap()
        let finishButton = relaunched.buttons["finishButton"]
        XCTAssertTrue(finishButton.waitForExistence(timeout: 10))
        finishButton.tap()

        XCTAssertTrue(relaunched.buttons["timelineRow"].waitForExistence(timeout: 10))
    }

    func testBottleDiaperQuickActionsAndEventEditDelete() {
        let app = launch(locale: "en", mode: .seedEmptyBaby)
        waitForHome(app, baby: "Freja")

        // Log bottle via quick action bar.
        app.buttons["quickAction-bottle"].tap()
        let preset90 = app.buttons["preset-90"]
        XCTAssertTrue(preset90.waitForExistence(timeout: 10))
        preset90.tap()
        app.buttons["saveButton"].tap()
        XCTAssertTrue(app.buttons["timelineRow"].waitForExistence(timeout: 10))

        // Tap timeline row to edit bottle to 120 ml + note.
        app.buttons["timelineRow"].firstMatch.tap()
        let preset120 = app.buttons["preset-120"]
        XCTAssertTrue(preset120.waitForExistence(timeout: 10))
        preset120.tap()
        type("Warm", into: app.textFields["noteField"])
        app.buttons["editSaveButton"].tap()
        let updatedRow = app.buttons["timelineRow"].firstMatch
        let has120 = NSPredicate(format: "label CONTAINS %@", "120")
        expectation(for: has120, evaluatedWith: updatedRow)
        waitForExpectations(timeout: 10)

        // Log diaper via quick action bar (tapping a diaper option logs immediately and auto-dismisses).
        app.buttons["quickAction-diaper"].tap()
        let peeSmall = app.buttons["diaper-pee-small"]
        XCTAssertTrue(peeSmall.waitForExistence(timeout: 10))
        peeSmall.tap()
        let sheetGone = NSPredicate(format: "exists == false")
        expectation(for: sheetGone, evaluatedWith: app.descendants(matching: .any)["logSheet"])
        waitForExpectations(timeout: 10)

        // Delete newest timeline row (the diaper) via edit sheet delete button.
        let countTwo = NSPredicate(format: "count == 2")
        expectation(for: countTwo, evaluatedWith: app.buttons.matching(identifier: "timelineRow"))
        waitForExpectations(timeout: 10)

        app.buttons["timelineRow"].firstMatch.tap()
        let deleteButton = app.buttons["deleteEventButton"]
        scrollTo(deleteButton, in: app)
        deleteButton.tap()
        app.alerts.buttons["confirmDeleteButton"].firstMatch.tap()

        let countOne = NSPredicate(format: "count == 1")
        expectation(for: countOne, evaluatedWith: app.buttons.matching(identifier: "timelineRow"))
        waitForExpectations(timeout: 10)
    }
}
