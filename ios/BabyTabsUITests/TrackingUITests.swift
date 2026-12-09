import XCTest

/// AC2: All tracking flows work 100% offline — Sleep, Breastfeed, Bottle, Diaper, Vitamin D
/// (including "Missed yesterday" note), Quick Actions, and timeline event edit/delete.
@MainActor
final class TrackingUITests: LocalUITestCase {
    func testVitaminDMissedYesterdayAndOneTapLog() {
        let app = launch(locale: "en", mode: .seedSample)
        waitForHome(app, baby: "Freja")

        let vitDRow = app.descendants(matching: .any)["status-vitaminD"]
        XCTAssertTrue(vitDRow.waitForExistence(timeout: 10))
        XCTAssertTrue(vitDRow.label.contains("Missed yesterday"), "expected Missed yesterday note, got: \(vitDRow.label)")
        shot(app, "ac2-today-missed-vitamind")

        app.buttons["quickAction-vitaminD"].tap()
        let taken = NSPredicate(format: "label CONTAINS %@", "Alex")
        expectation(for: taken, evaluatedWith: vitDRow)
        waitForExpectations(timeout: 10)
        XCTAssertFalse(vitDRow.label.contains("Missed yesterday"))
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

        let vitaminD = app.buttons["quickAction-vitaminD"]
        vitaminD.tap()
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

        app.buttons["quickAction-sleep"].tap()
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

        // The inactive tile is the Switch button; the feeding one reads as one element.
        let switchTile = app.buttons["switchSideButton"]
        XCTAssertTrue(switchTile.waitForExistence(timeout: 10))
        XCTAssertTrue(switchTile.label.hasSuffix("Switch to Right"), "switch tile label: \(switchTile.label)")
        XCTAssertEqual(app.descendants(matching: .any)["sideTile-left"].label, "Left, 0 min, Feeding")
        shot(app, "ac2-running-breastfeed")

        switchTile.tap()
        let rightTile = app.descendants(matching: .any)["sideTile-right"]
        XCTAssertTrue(rightTile.waitForExistence(timeout: 10), "switch did not start the right side")
        XCTAssertTrue(app.buttons["switchSideButton"].label.hasSuffix("Switch to Left"))
        app.buttons["pauseButton"].tap()

        // Paused: Resume continues the last side.
        let resumeButton = app.buttons["resumeButton"]
        XCTAssertTrue(resumeButton.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["sideTile-right"].label.hasSuffix("Paused"))
        resumeButton.tap()
        XCTAssertTrue(app.buttons["pauseButton"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.descendants(matching: .any)["sideTile-right"].label, "Right, 0 min, Feeding")

        // Paused: tapping the other tile resumes on that side.
        app.buttons["pauseButton"].tap()
        let leftTile = app.buttons["sideTile-left"]
        XCTAssertTrue(leftTile.waitForExistence(timeout: 10))
        leftTile.tap()
        XCTAssertTrue(app.buttons["pauseButton"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.descendants(matching: .any)["sideTile-left"].label, "Left, 0 min, Feeding")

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

    /// The running drawer in each language with minutes on both sides: Left started 13 min ago,
    /// switched to Right 4 min ago (app clock moved back per launch), then running, paused, saved.
    func testBreastfeedDrawerScreenshots() {
        func ago(_ minutes: Double) -> [String] {
            ["-babytabs-now", ISO8601DateFormatter().string(from: Date().addingTimeInterval(-minutes * 60))]
        }
        for locale in ["en", "sv"] {
            let started = launch(locale: locale, mode: .seedEmptyBaby, extraArguments: ago(13))
            waitForHome(started)
            started.buttons["quickAction-breastfeed"].tap()
            XCTAssertTrue(started.buttons["startLeftButton"].waitForExistence(timeout: 10))
            started.buttons["startLeftButton"].tap()
            XCTAssertTrue(started.buttons["switchSideButton"].waitForExistence(timeout: 10))
            started.terminate()

            let switched = launch(locale: locale, mode: .keepStore, extraArguments: ago(4))
            waitForHome(switched)
            switched.buttons["runningBreastfeedRow"].tap()
            XCTAssertTrue(switched.buttons["switchSideButton"].waitForExistence(timeout: 10))
            switched.buttons["switchSideButton"].tap()
            XCTAssertTrue(switched.descendants(matching: .any)["sideTile-right"].waitForExistence(timeout: 10))
            switched.terminate()

            let app = launch(locale: locale, mode: .keepStore, extraArguments: ["-babytabs-saved-delay", "30"])
            waitForHome(app)
            app.buttons["runningBreastfeedRow"].tap()
            XCTAssertTrue(app.buttons["pauseButton"].waitForExistence(timeout: 10))
            shot(app, "breastfeed-running-\(locale)")
            app.buttons["pauseButton"].tap()
            XCTAssertTrue(app.buttons["resumeButton"].waitForExistence(timeout: 10))
            shot(app, "breastfeed-paused-\(locale)")
            app.buttons["finishButton"].tap()
            XCTAssertTrue(app.staticTexts["savedTitle"].waitForExistence(timeout: 10))
            shot(app, "breastfeed-saved-\(locale)")
            app.terminate()
        }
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
