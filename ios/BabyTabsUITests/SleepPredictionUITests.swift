import XCTest

/// R5/R6: the Sleep card above the status list (SWF-78), the Sleep plan it opens (a press on its track
/// doesn't), and its window following a sleep started, marked night (SWF-71) and stopped from the
/// quick-action bar; the plan's day strip and nap count (SWF-72).
@MainActor
final class SleepPredictionUITests: LocalUITestCase {
    func testLineOpensTheSleepPlanAndFollowsASleep() {
        let app = launch(sleep: "awake", at: "10:30")
        sleepWindowLabel(app, contains: "Next nap")
        let line = sleepCard(app)
        let list = app.descendants(matching: .any)["statusList"]
        XCTAssertTrue(list.waitForExistence(timeout: 10), "R5: no status list")
        XCTAssertLessThanOrEqual(line.frame.maxY, list.frame.minY, "R5: card \(line.frame) list \(list.frame)")
        let development = app.descendants(matching: .any)["developmentCard"]
        if development.exists { XCTAssertLessThanOrEqual(development.frame.maxY, line.frame.minY) }
        XCTAssertFalse(app.descendants(matching: .any)["status-sleep"].exists, "C1: Today still has a Sleep row")

        // C3: holding the track shows its bubble and opens nothing; a quick tap on the card does.
        let sheet = app.descendants(matching: .any)["sleepPlanSheet"]
        app.descendants(matching: .any)["sleepTrack"].press(forDuration: 1.0)
        XCTAssertTrue(app.buttons["quickAction-sleep"].isHittable, "C3: pressing the track covered Today")
        XCTAssertFalse(sheet.exists, "C3: pressing the track opened the Sleep plan")
        line.tap()
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "R6: no Sleep plan")
        for id in ["sleepPlanNap-0", "sleepPlanNap-1", "sleepPlanBedtime"] {
            XCTAssertTrue(app.descendants(matching: .any)[id].exists, "R6: Sleep plan has no \(id)")
        }
        // SWF-72: the day strip, and a nap count that survives closing and reopening the plan.
        XCTAssertTrue(app.descendants(matching: .any)["sleepPlanDayStrip"].exists, "P1: no day strip")
        var naps = app.segmentedControls["sleepPlanNapCount"]
        scrollTo(naps, in: app)
        naps.buttons["3"].tap()
        XCTAssertTrue(naps.buttons["3"].isSelected, "P1: 3 naps not selected")
        let done = app.buttons["sleepPlanDone"]
        scrollTo(done, in: app)
        done.tap()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: sheet)
        waitForExpectations(timeout: 10)
        line.tap()
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "P1: Sleep plan didn't reopen")
        XCTAssertTrue(app.descendants(matching: .any)["sleepPlanDayStrip"].exists, "P1: no day strip on reopen")
        naps = app.segmentedControls["sleepPlanNapCount"]
        scrollTo(naps, in: app)
        XCTAssertTrue(naps.buttons["3"].isSelected, "P1: 3 naps not kept")
        scrollTo(done, in: app)
        done.tap()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: sheet)
        waitForExpectations(timeout: 10)

        app.buttons["quickAction-sleep"].tap()
        let wake = sleepWindowLabel(app, contains: "Wake")
        let napWake = wake.label
        app.buttons["runningSleepRow"].tap()
        let stop = app.buttons["stopSleepButton"]
        XCTAssertTrue(stop.waitForExistence(timeout: 10), "R6: no sleep drawer")
        // SWF-71: the Night sleep switch shows the nap, and a flip saves at once and moves the line.
        let night = app.switches["nightSleepToggle"]
        XCTAssertTrue(night.waitForExistence(timeout: 10), "N1: no Night sleep switch")
        XCTAssertEqual(night.value as? String, "0", "N1: a 10:30 sleep isn't shown as a nap")
        night.switches.firstMatch.tap()
        expectation(for: NSPredicate(format: "value == '1'"), evaluatedWith: night)
        waitForExpectations(timeout: 10)
        expectation(for: NSPredicate(format: "label != %@", napWake), evaluatedWith: wake)
        waitForExpectations(timeout: 10)
        stop.tap()
        sleepWindowLabel(app, contains: "Next nap")
    }
}
