import XCTest

/// R1–R3: fresh onboarding (Name → join or start → Add Baby → Today), a sleep and a breastfeed started from the
/// quick-action bar, the drawer's side, pause and resume wiring, and both sessions surviving a relaunch.
@MainActor
final class OnboardingAndSessionsUITests: LocalUITestCase {
    func testOnboardingThenRunningSessionsSurviveARestart() {
        let app = launch(locale: "en", mode: .reset)

        // R1: straight to the Name step, no sign-in or unreachable screen.
        let nameField = app.textFields["nameField"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 15), "R1: no name screen on fresh launch")
        XCTAssertFalse(app.textFields["emailField"].exists)
        XCTAssertFalse(app.staticTexts["unreachableMessage"].exists)
        type("Alex", into: nameField)
        app.buttons["continueButton"].tap()

        // SWF-198: join or start. Join says how, and Back returns to the choice.
        let join = app.buttons["chooseJoinButton"]
        XCTAssertTrue(join.waitForExistence(timeout: 15), "R1: no choice after the name")
        join.tap()
        XCTAssertTrue(app.staticTexts["joinUnavailable"].waitForExistence(timeout: 10), "R1: no join screen")
        XCTAssertFalse(app.buttons["pasteInviteButton"].exists, "R1: paste is offered without iCloud")
        goBack(app)
        let startNew = app.buttons["chooseStartButton"]
        XCTAssertTrue(startNew.waitForExistence(timeout: 10), "R1: Back didn't return to the choice")
        startNew.tap()

        // Add Baby offers a backup import.
        let babyNameField = app.textFields["babyNameField"]
        XCTAssertTrue(babyNameField.waitForExistence(timeout: 15), "R1: no add baby screen")
        XCTAssertTrue(app.buttons["importBackupButton"].exists, "R1: no import on Add Baby")
        let addBaby = app.buttons["addBabyButton"]
        XCTAssertEqual(addBaby.label, "Add baby", "R1: the button names a baby before one is typed")
        type("Freja\n", into: babyNameField)
        XCTAssertEqual(addBaby.label, "Add Freja", "R1: the button doesn't name the baby")
        XCTAssertFalse(app.buttons["swatch-sage"].exists, "R1: Add Baby asks for a color")
        addBaby.tap()
        waitForHome(app, baby: "Freja")

        // R3: one-tap sleep marks its quick action as running.
        let sleep = app.buttons["quickAction-sleep"]
        XCTAssertEqual(sleep.value as? String ?? "", "")
        sleep.tap()
        expectation(for: NSPredicate(format: "value == %@", "Running"), evaluatedWith: sleep)
        waitForExpectations(timeout: 10)
        XCTAssertTrue(app.buttons["runningSleepRow"].exists, "R2: sleep did not start")

        // R3: the drawer: start left, switch, pause, resume, then the other tile while paused.
        app.buttons["quickAction-feed"].tap()
        let startLeft = app.buttons["startLeftButton"]
        XCTAssertTrue(startLeft.waitForExistence(timeout: 10), "R3: no breastfeed drawer")
        startLeft.tap()
        let switchTile = app.buttons["switchSideButton"]
        XCTAssertTrue(switchTile.waitForExistence(timeout: 10), "R3: left did not start")
        switchTile.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["sideTile-right"].waitForExistence(timeout: 10),
            "R3: switch did not start the right side")
        app.buttons["pauseButton"].tap()
        let resume = app.buttons["resumeButton"]
        XCTAssertTrue(resume.waitForExistence(timeout: 10), "R3: pause did nothing")
        resume.tap()
        XCTAssertTrue(app.buttons["pauseButton"].waitForExistence(timeout: 10), "R3: resume did nothing")
        app.buttons["pauseButton"].tap()
        let leftTile = app.buttons["sideTile-left"]
        XCTAssertTrue(leftTile.waitForExistence(timeout: 10), "R3: no paused left tile")
        leftTile.tap()
        XCTAssertTrue(app.buttons["pauseButton"].waitForExistence(timeout: 10), "R3: the paused tile did not resume")
        // Feeding again on the left: that tile is no longer a button, the right one is the switch.
        XCTAssertTrue(app.buttons["switchSideButton"].exists, "R3: not feeding on the left")

        // SWF-175: a bottle during the feed saves in two taps, and the feed keeps running.
        app.buttons["logBottleButton"].tap()
        let preset60 = app.buttons["preset-60"]
        XCTAssertTrue(preset60.waitForExistence(timeout: 10), "R3: Log bottle didn't open the amounts")
        XCTAssertFalse(app.buttons["startLeftButton"].exists, "R3: a second breastfeed is offered")
        preset60.tap()
        XCTAssertTrue(app.buttons["timelineRow"].waitForExistence(timeout: 10), "R3: no bottle during the feed")
        let feed = app.buttons["quickAction-feed"]
        expectation(for: NSPredicate(format: "value == %@ AND hittable == true", "Running"), evaluatedWith: feed)
        waitForExpectations(timeout: 10)

        // R1/R2: relaunch without reset lands on Today with the baby and both sessions still running.
        app.terminate()
        let relaunched = launch(locale: "en", mode: .keepStore)
        waitForHome(relaunched, baby: "Freja")
        let runningSleep = relaunched.buttons["runningSleepRow"]
        XCTAssertTrue(runningSleep.waitForExistence(timeout: 10), "R2: running sleep lost on relaunch")
        XCTAssertTrue(relaunched.buttons["runningBreastfeedRow"].exists, "R2: running breastfeed lost on relaunch")

        // The running timeline row opens the sleep sheet (the Sleep card opens the Sleep plan, SWF-78).
        runningSleep.tap()
        let stop = relaunched.buttons["stopSleepButton"]
        XCTAssertTrue(stop.waitForExistence(timeout: 10), "AC5: running sleep row did not open the sheet")
        // AC4: -5m then -10m move the start back 15 min; a note typed while running is kept. Checked on
        // the start's clock time: the elapsed text depends on how slow the runner is.
        let startedAt = relaunched.descendants(matching: .any)["sleepStartedAt"]
        XCTAssertTrue(startedAt.waitForExistence(timeout: 10), "AC4: no start time on the sleep sheet")
        let start = clockMinutes(startedAt.label)
        relaunched.buttons["backdate-5"].tap()
        expectation(
            for: NSPredicate(format: "label CONTAINS %@", clockTime(start - 5)), evaluatedWith: startedAt)
        waitForExpectations(timeout: 10)
        relaunched.buttons["backdate-10"].tap()
        expectation(
            for: NSPredicate(format: "label CONTAINS %@", clockTime(start - 15)), evaluatedWith: startedAt)
        waitForExpectations(timeout: 10)
        type("Pram", into: relaunched.textFields["runningSleepNoteField"])
        stop.tap()
        let relaunchedSleep = relaunched.buttons["quickAction-sleep"]
        expectation(for: NSPredicate(format: "value == %@", ""), evaluatedWith: relaunchedSleep)
        waitForExpectations(timeout: 10)
        let logged = relaunched.buttons.matching(identifier: "timelineRow")
        expectation(for: NSPredicate(format: "count == 2"), evaluatedWith: logged)
        waitForExpectations(timeout: 10)
        relaunched.buttons["runningBreastfeedRow"].tap()
        let finish = relaunched.buttons["finishButton"]
        XCTAssertTrue(finish.waitForExistence(timeout: 10), "R2: no breastfeed drawer after relaunch")
        finish.tap()
        expectation(
            for: NSPredicate(format: "count == 3"), evaluatedWith: logged)
        waitForExpectations(timeout: 10)
        XCTAssertEqual(relaunched.buttons["quickAction-feed"].value as? String ?? "", "")

        // AC3: long-press Sleep → Started 10m ago starts a sleep ten minutes back.
        relaunchedSleep.press(forDuration: 1.0)
        let started10 = relaunched.buttons["sleepMenu-started10m"]
        XCTAssertTrue(started10.waitForExistence(timeout: 10), "AC3: no Sleep menu on long-press")
        started10.tap()
        expectation(for: NSPredicate(format: "value == %@", "Running"), evaluatedWith: relaunchedSleep)
        waitForExpectations(timeout: 10)
        // The running bar button opens the sheet (the timeline may have grouped the new sleep).
        relaunchedSleep.tap()
        // Opened seconds after the start, so 10 min, or 11 if a minute turned over in between.
        expectation(
            for: NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", "10 min", "11 min"),
            evaluatedWith: relaunched.staticTexts["sleepStartedAgo"])
        waitForExpectations(timeout: 10)
    }

    /// Minutes after midnight of the `HH:MM` in a label ("Started, 08:55").
    private func clockMinutes(_ label: String) -> Int {
        guard let match = label.firstMatch(of: /(\d{2}):(\d{2})/), let h = Int(match.1), let m = Int(match.2) else {
            XCTFail("AC4: no HH:MM in \"\(label)\"")
            return 0
        }
        return h * 60 + m
    }

    private func clockTime(_ minutes: Int) -> String {
        let wrapped = (minutes % 1440 + 1440) % 1440
        return String(format: "%02d:%02d", wrapped / 60, wrapped % 60)
    }
}
