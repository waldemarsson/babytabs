import XCTest

/// R5: Today's layout on the sample seed, which only a real render can measure.
@MainActor
final class TodayLayoutUITests: LocalUITestCase {
    /// The timeline starts high enough to see (512 pt on an iPhone 17 with the old cards; SWF-78's
    /// Sleep card, taller than the prediction line and Sleep row it replaced, puts it at 516 pt, so
    /// the guard is 530 pt) once the development line is dismissed, which also leaves Development reachable
    /// from the age (SWF-189), and the read-only status rows open nothing and log nothing when tapped.
    func testTimelineStartsHighAndStatusRowsAreReadOnly() {
        let app = launch(
            locale: "en", mode: .seedSample,
            // iOS draws shorter lines when the language list is short, as CI's is: 44 pt must hold there too (SWF-199).
            extraArguments: ["-babytabs-now", "2026-12-09T14:30:00+01:00", "-AppleLanguages", "(en)"])
        waitForHome(app)
        let timeline = app.descendants(matching: .any)["timeline"]
        XCTAssertTrue(timeline.waitForExistence(timeout: 10), "R5: no timeline")

        let line = app.buttons["developmentCard"]
        XCTAssertTrue(line.waitForExistence(timeout: 10), "D1: no Development line")
        let card = sleepCard(app)
        XCTAssertLessThanOrEqual(line.frame.maxY, card.frame.minY, "D1: line \(line.frame) card \(card.frame)")
        let dismiss = app.buttons["dismissDevelopment"]
        XCTAssertEqual(dismiss.label, "Hide this week")
        // Positions come rounded to pixels: 44 pt reads as 43.99….
        XCTAssertGreaterThanOrEqual(
            min(dismiss.frame.width, dismiss.frame.height), 43.9, "D2: ✕ \(dismiss.frame)")
        let lineHeight = line.frame.height
        let withLine = timeline.frame.minY
        dismiss.tap()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: line)
        waitForExpectations(timeout: 10)
        XCTAssertTrue(app.buttons["quickAction-sleep"].isHittable, "D2: ✕ opened something")
        XCTAssertLessThanOrEqual(timeline.frame.minY, 530, "R5: timeline starts at \(timeline.frame.minY) pt")
        XCTAssertEqual(withLine - timeline.frame.minY, lineHeight + 10, accuracy: 1, "D2: \(withLine) pt with the line")
        let age = app.buttons["babyAge"]
        XCTAssertGreaterThanOrEqual(age.frame.height, 43.9, "D6: the age is \(age.frame)")
        age.tap()
        XCTAssertTrue(
            app.staticTexts["nowSection"].waitForExistence(timeout: 10), "D6: the age didn't open Development")
        goBack(app)
        XCTAssertTrue(timeline.waitForExistence(timeout: 10), "D6: not back on Today")
        XCTAssertFalse(line.exists, "D3: the line came back")

        let rows = app.buttons.matching(identifier: "timelineRow")
        let before = rows.count
        let quickAction = app.buttons["quickAction-sleep"]
        for kind in ["feed", "diaper", "vitaminD"] {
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

        for _ in 0..<4 { app.swipeUp() }
        let last = rows.element(boundBy: rows.count - 1)
        XCTAssertLessThanOrEqual(
            last.frame.maxY, quickAction.frame.minY, "SWF-196: the tray covers the last row \(last.frame)")
    }
}
