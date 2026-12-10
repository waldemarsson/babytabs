import XCTest

/// R5/R6: the nap prediction line above the status list, the Sleep plan it opens, and the line
/// following a sleep started and stopped from the quick-action bar.
@MainActor
final class SleepPredictionUITests: LocalUITestCase {
    func testLineOpensTheSleepPlanAndFollowsASleep() {
        let app = launch(sleep: "awake", at: "10:30")
        let line = predictionLine(app, contains: "Next nap")
        let list = app.descendants(matching: .any)["statusList"]
        XCTAssertTrue(list.waitForExistence(timeout: 10), "R5: no status list")
        XCTAssertLessThanOrEqual(line.frame.maxY, list.frame.minY, "R5: line \(line.frame) list \(list.frame)")
        let development = app.descendants(matching: .any)["developmentCard"]
        if development.exists { XCTAssertLessThanOrEqual(development.frame.maxY, line.frame.minY) }
        XCTAssertFalse(app.descendants(matching: .any)["status-sleep"].label.contains("Next nap"))

        line.tap()
        let sheet = app.descendants(matching: .any)["sleepPlanSheet"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "R6: no Sleep plan")
        for id in ["sleepPlanNap-0", "sleepPlanNap-1", "sleepPlanBedtime"] {
            XCTAssertTrue(app.descendants(matching: .any)[id].exists, "R6: Sleep plan has no \(id)")
        }
        app.buttons["sleepPlanDone"].tap()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: sheet)
        waitForExpectations(timeout: 10)

        app.buttons["quickAction-sleep"].tap()
        predictionLine(app, contains: "Expected wake")
        app.buttons["runningSleepRow"].tap()
        let stop = app.buttons["stopSleepButton"]
        XCTAssertTrue(stop.waitForExistence(timeout: 10), "R6: no sleep drawer")
        stop.tap()
        predictionLine(app, contains: "Next nap")
    }
}
