import XCTest

/// SWF-172 evidence: the Time row of the bottle and diaper sheets, the four edit screens and Log past
/// sleep, in both languages and in Swedish night mode. The region follows the simulator, or
/// `TEST_RUNNER_BABYTABS_REGION=en_US`.
@MainActor
final class EditTimeScreenshots: LocalUITestCase {
    func testEnglish() { captureAll(locale: "en", prefix: "en") }
    func testSwedish() { captureAll(locale: "sv", prefix: "sv") }
    func testSwedishNight() { captureAll(locale: "sv", prefix: "sv-night", night: true) }

    private func captureAll(locale: String, prefix: String, night: Bool = false) {
        var arguments = [
            "-babytabs-now", "2026-12-09T14:30:00+01:00", "-babytabs-night-mode", night ? "YES" : "NO",
            "-babytabs-saved-delay", "3",
        ]
        if let region = ProcessInfo.processInfo.environment["BABYTABS_REGION"] {
            // The US default clock too, whatever the simulator says.
            arguments += ["-AppleLocale", region, "-AppleICUForce12HourTime", "YES"]
        }
        let app = launch(locale: locale, mode: .seedSample, extraArguments: arguments)
        waitForHome(app)
        let name = { (step: String) in "\(prefix)-\(step)" }

        // The log sheets, untouched and with a picked time.
        app.buttons["quickAction-bottle"].tap()
        let preset = app.buttons["preset-120"]
        XCTAssertTrue(preset.waitForExistence(timeout: 10), "no bottle sheet")
        preset.tap()
        settle()
        shot(app, name("log-bottle-now"))
        app.buttons["logTimeRow"].tap()
        pickHour("11", in: app)
        let hour = app.pickerWheels.element(boundBy: 1).value as? String ?? ""
        XCTAssertTrue(hour.contains("11"), "the wheel left the picked time: \(hour)")
        XCTAssertTrue(app.buttons["logTimeRow"].label.contains("11:30"), app.buttons["logTimeRow"].label)
        shot(app, name("log-bottle-picked"))
        app.buttons["saveButton"].tap()
        XCTAssertTrue(app.staticTexts["savedSubtitle"].waitForExistence(timeout: 10), "bottle not saved")
        shot(app, name("log-bottle-saved"))
        app.buttons["backToTodayButton"].tap()

        app.buttons["quickAction-diaper"].tap()
        XCTAssertTrue(app.buttons["diaper-pee-small"].waitForExistence(timeout: 10), "no diaper sheet")
        shot(app, name("log-diaper-now"))
        app.buttons["logTimeRow"].tap()
        pickHour("11", in: app)
        shot(app, name("log-diaper-picked"))
        dismissSheet(app)

        // The four edit screens.
        open("120 ml", in: app)
        shot(app, name("edit-bottle"))
        app.buttons["customAmountButton"].tap()
        XCTAssertTrue(app.textFields["customAmountField"].waitForExistence(timeout: 10), "no other amount")
        shot(app, name("edit-bottle-other"))
        app.buttons["editCancelButton"].tap()

        open(locale == "sv" ? "Båda, stor" : "Both, large", in: app)
        shot(app, name("edit-diaper"))
        openClock("editTimePicker", in: app)
        pickHour("11", in: app)
        shot(app, name("edit-diaper-clock"))
        dismissSheet(app)
        app.buttons["editCancelButton"].tap()

        open(locale == "sv" ? "V10/H8" : "L10/R8", in: app)
        shot(app, name("edit-breastfeeding"))
        app.buttons["side-1"].tap()
        XCTAssertTrue(app.datePickers["sideStart-1"].waitForExistence(timeout: 10), "no side editor")
        shot(app, name("edit-breastfeeding-row"))
        openClock("sideStart-1", in: app)
        pickHour("11", in: app)
        dismissSheet(app)
        XCTAssertTrue(app.staticTexts["sideError"].waitForExistence(timeout: 10), "no side error")
        shot(app, name("edit-breastfeeding-error"))
        app.buttons["side-1"].tap()
        app.buttons["side-1"].swipeLeft()
        shot(app, name("edit-breastfeeding-swipe"))
        app.buttons["editCancelButton"].tap()

        open("45 min", in: app)
        shot(app, name("edit-sleep-nap"))
        app.switches["nightSleepToggle"].switches.firstMatch.tap()
        shot(app, name("edit-sleep-night"))
        app.buttons["editCancelButton"].tap()

        app.buttons["quickAction-sleep"].press(forDuration: 1.0)
        app.buttons["sleepMenu-logPast"].tap()
        XCTAssertTrue(app.buttons["savePastSleepButton"].waitForExistence(timeout: 10), "no Log past sleep")
        shot(app, name("log-past-sleep"))
        app.buttons["cancelPastSleepButton"].tap()

        app.buttons["quickAction-sleep"].tap()
        let running = app.buttons["runningSleepRow"]
        XCTAssertTrue(running.waitForExistence(timeout: 10), "no running sleep")
        running.tap()
        app.buttons["changeStartButton"].tap()
        XCTAssertTrue(app.pickerWheels.firstMatch.waitForExistence(timeout: 10), "no start editor")
        shot(app, name("change-start"))
    }

    /// AC2: only the time changes; the bottle moves in the timeline, then to yesterday, and Today follows.
    func testBottleMoves() {
        let app = launch(
            locale: "en", mode: .seedSample, extraArguments: ["-babytabs-now", "2026-12-09T14:30:00+01:00"])
        waitForHome(app)
        app.swipeUp()
        shot(app, "move-1-before")
        open("120 ml", in: app)
        openClock("editTimePicker", in: app)
        pickHour("11", in: app)
        dismissSheet(app)
        shot(app, "move-2-edited")
        app.buttons["editSaveButton"].tap()
        expectation(for: NSPredicate(format: "label CONTAINS %@", "11:44"), evaluatedWith: row("120 ml", in: app))
        waitForExpectations(timeout: 10)
        shot(app, "move-3-same-day")

        // The calendar goes back to the birth date (30 Sep) and no further, then moves it to yesterday.
        open("120 ml", in: app)
        app.datePickers["editTimePicker"].buttons["9 Dec 2026"].tap()
        let previous = app.buttons["DatePicker.PreviousMonth"]
        XCTAssertTrue(previous.waitForExistence(timeout: 10), "no calendar")
        XCTAssertFalse(app.buttons["DatePicker.NextMonth"].isEnabled, "the calendar offers next month")
        shot(app, "limit-calendar-now")
        for _ in 0..<3 { previous.tap() }
        expectation(for: NSPredicate(format: "enabled == false"), evaluatedWith: previous)
        waitForExpectations(timeout: 10)
        shot(app, "limit-calendar-birth")
        let yesterday = app.buttons["Tuesday, 8 December"]
        for _ in 0..<4 where !yesterday.waitForExistence(timeout: 1) { app.buttons["DatePicker.NextMonth"].tap() }
        yesterday.tap()
        dismissSheet(app)
        shot(app, "move-4-yesterday-edited")
        app.buttons["editSaveButton"].tap()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: row("120 ml", in: app))
        waitForExpectations(timeout: 10)
        shot(app, "move-5-today-after")
        app.buttons["previousDayButton"].tap()
        XCTAssertTrue(row("120 ml", in: app).waitForExistence(timeout: 10), "not on yesterday's timeline")
        shot(app, "move-6-yesterday")
    }

    /// AC3: the wheel turned past now comes back to it.
    func testWheelStopsAtNow() {
        let app = launch(
            locale: "en", mode: .seedSample, extraArguments: ["-babytabs-now", "2026-12-09T14:30:00+01:00"])
        waitForHome(app)
        app.buttons["quickAction-bottle"].tap()
        let time = app.buttons["logTimeRow"]
        XCTAssertTrue(time.waitForExistence(timeout: 10), "no bottle sheet")
        time.tap()
        pickHour("11", in: app)
        let wheel = app.pickerWheels.element(boundBy: app.pickerWheels.count - 2)
        expectation(for: NSPredicate(format: "value BEGINSWITH %@", "11"), evaluatedWith: wheel)
        waitForExpectations(timeout: 10)
        shot(app, "limit-wheel-11")
        // Lands past 14 and springs back, so `adjust`, which checks where it ends, can't be used.
        wheel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(
                forDuration: 0.05, thenDragTo: wheel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.0)),
                withVelocity: .slow, thenHoldForDuration: 0.3)
        expectation(for: NSPredicate(format: "value BEGINSWITH %@", "14"), evaluatedWith: wheel)
        waitForExpectations(timeout: 10)
        XCTAssertTrue(time.label.contains("14:30"), time.label)
        shot(app, "limit-wheel-now")
    }

    /// A tap's fade and the wheel's spin run on past the accessibility tree; the picture has to show the end.
    private func settle() { _ = XCTWaiter.wait(for: [XCTestExpectation(description: "settle")], timeout: 1.5) }

    private func row(_ text: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(identifier: "timelineRow").matching(NSPredicate(format: "label CONTAINS %@", text))
            .firstMatch
    }

    private func open(_ text: String, in app: XCUIApplication) {
        let row = row(text, in: app)
        XCTAssertTrue(row.waitForExistence(timeout: 10), "no \(text) row")
        scrollTo(row, in: app)
        row.tap()
        XCTAssertTrue(app.buttons["editSaveButton"].waitForExistence(timeout: 10), "no edit sheet for \(text)")
    }

    /// Taps a compact picker's time, next to its date.
    private func openClock(_ picker: String, in app: XCUIApplication) {
        app.datePickers[picker].buttons.matching(NSPredicate(format: "label MATCHES %@", "[0-9]{2}:[0-9]{2}"))
            .firstMatch.tap()
    }

    /// The hour is next to last: the log sheets' wheel starts with the day, and there is no AM/PM.
    private func pickHour(_ hour: String, in app: XCUIApplication) {
        XCTAssertTrue(app.pickerWheels.firstMatch.waitForExistence(timeout: 10), "no time wheels")
        app.pickerWheels.element(boundBy: app.pickerWheels.count - 2).adjust(toPickerWheelValue: hour)
        settle()
    }
}
