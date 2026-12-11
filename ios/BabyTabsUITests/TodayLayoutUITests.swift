import XCTest

/// R5: Today's layout on the sample seed, which only a real render can measure.
@MainActor
final class TodayLayoutUITests: LocalUITestCase {
    /// The timeline starts at least 100 pt higher than with the old cards (512 pt on an iPhone 17;
    /// SWF-59's prediction line adds ~40 pt, so the guard is 460 pt, 455 pt measured), and the
    /// read-only status rows open nothing and log nothing when tapped.
    func testTimelineStartsHighAndStatusRowsAreReadOnly() {
        let app = launch(
            locale: "en", mode: .seedSample, extraArguments: ["-babytabs-now", "2026-12-09T14:30:00+01:00"])
        waitForHome(app)
        let timeline = app.descendants(matching: .any)["timeline"]
        XCTAssertTrue(timeline.waitForExistence(timeout: 10), "R5: no timeline")
        XCTAssertLessThanOrEqual(timeline.frame.minY, 460, "R5: timeline starts at \(timeline.frame.minY) pt")

        let rows = app.buttons.matching(identifier: "timelineRow")
        let before = rows.count
        let quickAction = app.buttons["quickAction-sleep"]
        for kind in ["sleep", "feed", "diaper", "vitaminD"] {
            let status = app.descendants(matching: .any)["status-\(kind)"]
            XCTAssertTrue(status.waitForExistence(timeout: 10), "R5: no \(kind) row")
            status.tap()
            // Settled: the bar is still on top, so nothing was presented over Today.
            XCTAssertTrue(quickAction.isHittable, "R5: \(kind) row covered Today")
            for sheet in ["logSheet", "runningDrawer", "sleepPlanSheet"] {
                XCTAssertFalse(app.descendants(matching: .any)[sheet].exists, "R5: \(kind) row opened \(sheet)")
            }
        }
        XCTAssertEqual(rows.count, before, "R5: a status row logged an event")
        XCTAssertFalse(app.buttons["runningSleepRow"].exists, "R5: a status row started a sleep")
    }
}
