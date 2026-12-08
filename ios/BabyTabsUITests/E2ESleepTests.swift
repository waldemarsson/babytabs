import XCTest

/// Sleep logging against the local backend (I4). Two sign-ins per test (API sign-up, app sign-in):
/// request-code allows 5 per minute per IP, so `ios/scripts/e2e-test.sh` runs this class on its own.
final class E2ESleepTests: E2ETestCase {
    private static let stockholm = TimeZone(identifier: "Europe/Stockholm")!

    // AC1, AC2, AC7 (E4, E5). Born yesterday: half an hour ago is always allowed, two days ago
    // never.
    func testTileBarAndSleepDrawer() async throws {
        waitOutMidnightIfClose()
        let email = uniqueEmail("sleep")
        let api = API(baseURL: apiURL)
        try await api.signUp(email: email, name: "Ann", test: self)
        try await api.createHousehold()
        _ = try await api.addBaby("Nova", birthDate: API.stockholmDate(daysAgo: 1))
        let app = launch()
        try signInToToday(app, email: email, baby: "Nova")

        // AC1 (SWF-25 AC5): one tap starts; the card fills, the row is LIVE, a tap opens the drawer.
        let tile = app.buttons["tile-sleep"]
        let runningRow = app.buttons["runningSleepRow"]
        let stop = app.buttons["stopSleepButton"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        tile.tap()
        XCTAssertTrue(runningRow.waitForExistence(timeout: 10), "no running row after start")
        XCTAssertTrue(runningRow.label.contains("LIVE"), runningRow.label)
        XCTAssertTrue(tile.label.contains("Asleep"), tile.label)
        shot(app, "ac1-running")
        tile.tap()
        XCTAssertTrue(stop.waitForExistence(timeout: 10), "the running card didn't open the drawer")
        shot(app, "ac1-drawer")
        stop.tap()
        XCTAssertTrue(app.staticTexts["savedTitle"].waitForExistence(timeout: 10), "no Saved confirmation")
        XCTAssertTrue(runningRow.waitForNonExistence(timeout: 10), "row still running after stop")
        XCTAssertTrue(app.descendants(matching: .any)["timeline"].waitForExistence(timeout: 10), "no finished sleep row")
        XCTAssertTrue(waitFor(tile, "label CONTAINS %@", "Awake"), tile.label)
        shot(app, "ac1-stopped")

        // AC2: the bar starts in one tap and opens the drawer while it runs; closing the drawer
        // leaves the sleep running; the LIVE row opens it too.
        let bar = app.buttons["quickAction-sleep"]
        bar.tap()
        // Back to back with the first sleep, so it may sit in a group: expand it.
        let group = app.buttons["sleepGroup"]
        if group.waitForExistence(timeout: 5) { group.tap() }
        XCTAssertTrue(runningRow.waitForExistence(timeout: 10), "the bar didn't start a sleep")
        bar.tap()
        XCTAssertTrue(stop.waitForExistence(timeout: 10), "the bar didn't open the drawer")
        shot(app, "ac2-running-screen")
        dismissSheet(app)
        XCTAssertTrue(stop.waitForNonExistence(timeout: 10), "drawer didn't close")
        XCTAssertTrue(runningRow.waitForExistence(timeout: 10), "closing the drawer stopped the sleep")
        shot(app, "ac2-running-row")
        runningRow.tap()
        XCTAssertTrue(stop.waitForExistence(timeout: 10), "running row didn't open the drawer")

        // Early in a minute, so "Started 30 min ago" doesn't round to 31 by the time it shows.
        waitForSecond(below: 5)
        let earlier = Date().addingTimeInterval(-30 * 60)
        app.buttons["changeStartButton"].tap()
        setStartPicker(app, to: earlier)
        XCTAssertFalse(stop.isEnabled, "Stop is enabled while the editor is open")
        shot(app, "ac2-editor")
        app.buttons["saveStartButton"].tap()
        let startedAgo = app.staticTexts["sleepStartedAgo"]
        XCTAssertTrue(app.buttons["changeStartButton"].waitForExistence(timeout: 10), "editor didn't close")
        XCTAssertEqual(startedAgo.label, "Started 30 min ago")
        shot(app, "ac2-started-30-min-ago")

        // E4: later today is pickable, and caught before it is sent.
        app.buttons["changeStartButton"].tap()
        setStartPicker(app, to: laterToday())
        app.buttons["saveStartButton"].tap()
        let error = app.staticTexts["errorMessage"]
        XCTAssertTrue(error.waitForExistence(timeout: 10))
        XCTAssertEqual(error.label, "The start time can't be in the future.")
        shot(app, "e4-start-in-future")
        app.buttons["cancelStartButton"].tap()
        XCTAssertTrue(error.waitForNonExistence(timeout: 5))

        // E5: the server rejects a start before the birth date.
        app.buttons["changeStartButton"].tap()
        setStartPicker(app, to: Date().addingTimeInterval(-2 * 24 * 3600))
        app.buttons["saveStartButton"].tap()
        XCTAssertTrue(error.waitForExistence(timeout: 10))
        XCTAssertEqual(error.label, "Start time can't be before the birth date.")
        XCTAssertTrue(app.buttons["saveStartButton"].isEnabled, "editor not usable after the error")
        shot(app, "e5-before-birth")
        app.buttons["cancelStartButton"].tap()

        // Stop → Saved → the drawer closes on Today.
        stop.tap()
        let saved = app.staticTexts["savedTitle"]
        XCTAssertTrue(saved.waitForExistence(timeout: 10), "no Saved confirmation")
        shot(app, "ac2-saved")
        XCTAssertEqual(saved.label, "Nap logged")
        XCTAssertTrue(app.staticTexts["savedSubtitle"].label.contains("–"), app.staticTexts["savedSubtitle"].label)
        XCTAssertTrue(saved.waitForNonExistence(timeout: 10), "drawer didn't close")
        XCTAssertFalse(app.buttons["runningSleepRow"].exists)
        shot(app, "ac2-today")
    }

    // AC3, AC7 (E1, E2, E3): a sleep started and changed through the API, as the PWA does.
    func testSleepStartedElsewhere() async throws {
        let email = uniqueEmail("sleep-pwa")
        let api = API(baseURL: apiURL)
        try await api.signUp(email: email, name: "Ann", test: self)
        try await api.createHousehold()
        let elsa = try await api.addBaby("Elsa")
        let app = launch()
        try signInToToday(app, email: email, baby: "Elsa")
        let tile = app.buttons["tile-sleep"]
        let running = app.buttons["runningSleepRow"]
        let stop = app.buttons["stopSleepButton"]
        // Today's error sits under the cards; the drawer has its own.
        let error = app.staticTexts["errorMessage"].firstMatch
        let drawerError = app.descendants(matching: .any)["runningDrawer"].staticTexts["errorMessage"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))

        // AC3: started elsewhere, shown after a pull, stopped here, ended for both.
        _ = try await api.startSleep(babyId: elsa)
        pullToRefresh(app)
        XCTAssertTrue(running.waitForExistence(timeout: 15), "API sleep not shown as running")
        shot(app, "ac3-running-from-api")
        tile.tap()
        XCTAssertTrue(stop.waitForExistence(timeout: 10))
        stop.tap()
        XCTAssertTrue(running.waitForNonExistence(timeout: 10))
        let lastSleep = try await api.today(babyId: elsa)["lastSleep"] as? [String: Any]
        XCTAssertEqual(lastSleep?["isActive"] as? Bool, false)
        XCTAssertNotNil(lastSleep?["endedAt"] as? String)
        XCTAssertTrue(app.staticTexts["savedTitle"].waitForNonExistence(timeout: 10), "drawer didn't close")
        shot(app, "ac3-stopped-in-app")

        // E1: Today is stale; the one-tap start conflicts and Today catches up.
        let elsewhere = try await api.startSleep(babyId: elsa)
        tile.tap()
        XCTAssertTrue(error.waitForExistence(timeout: 10))
        XCTAssertEqual(error.label, "A sleep is already running.")
        // Back to back with the sleep above, so its row may sit in a collapsed group: read the card.
        XCTAssertTrue(waitFor(tile, "label CONTAINS %@", "Asleep"), "Today didn't refresh to the running sleep")
        shot(app, "e1-already-running")

        // E2: stopped elsewhere while the drawer is open.
        tile.tap()
        XCTAssertTrue(stop.waitForExistence(timeout: 10))
        try await api.stopSleep(eventId: elsewhere)
        stop.tap()
        XCTAssertTrue(drawerError.waitForExistence(timeout: 10))
        XCTAssertEqual(drawerError.label, "This sleep has already been stopped.")
        shot(app, "e2-already-stopped")
        dismissSheet(app)
        XCTAssertTrue(waitFor(tile, "label CONTAINS %@", "Awake"), "Today didn't refresh after E2")

        // E3: deleted elsewhere while the drawer is open.
        let deleted = try await api.startSleep(babyId: elsa)
        pullToRefresh(app)
        XCTAssertTrue(waitFor(tile, "label CONTAINS %@", "Asleep"))
        tile.tap()
        XCTAssertTrue(stop.waitForExistence(timeout: 10))
        try await api.deleteEvent(deleted)
        stop.tap()
        XCTAssertTrue(drawerError.waitForExistence(timeout: 10))
        XCTAssertEqual(drawerError.label, "This sleep no longer exists.")
        XCTAssertTrue(stop.isHittable)
        shot(app, "e3-sleep-gone")
    }

    private func waitFor(_ element: XCUIElement, _ format: String, _ argument: String) -> Bool {
        XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: format, argument), object: element)], timeout: 10) == .completed
    }

    // MARK: Helpers

    /// E4 picks a later time today, which doesn't exist in the day's last minute; the test reaches
    /// it within a few minutes of starting, so a start from 23:55 waits for the new day.
    private func waitOutMidnightIfClose() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Self.stockholm
        let start = Date()
        guard calendar.component(.hour, from: start) == 23, calendar.component(.minute, from: start) >= 55 else { return }
        let midnight = calendar.startOfDay(for: start.addingTimeInterval(3600)).addingTimeInterval(5)
        RunLoop.current.run(until: midnight)
    }

    private func waitForSecond(below limit: Int) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Self.stockholm
        while calendar.component(.second, from: Date()) >= limit {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
    }

    /// Half an hour ahead, or 23:59 when that is already tomorrow (the picker stops at today).
    private func laterToday() -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Self.stockholm
        let later = Date().addingTimeInterval(30 * 60)
        if calendar.isDate(later, inSameDayAs: Date()) { return later }
        return calendar.date(bySettingHour: 23, minute: 59, second: 0, of: Date())!
    }

    /// Spins the start editor's wheels to `date` in Stockholm time: day ("Dec 3"),
    /// hour, minute and, on a 12-hour clock, AM/PM.
    private func setStartPicker(_ app: XCUIApplication, to date: Date) {
        let wheels = app.datePickers["startTimePicker"].pickerWheels
        XCTAssertTrue(wheels.firstMatch.waitForExistence(timeout: 10), "no start picker")

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Self.stockholm
        let hour = calendar.component(.hour, from: date)
        let minute = calendar.component(.minute, from: date)
        // The selected day reads "Today", but the wheel's values are all "Dec 5".
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.timeZone = Self.stockholm
        formatter.dateFormat = "MMM d"
        let day = formatter.string(from: date)
        // Already on today: adjusting from "Today" to "Dec 6" overshoots a day in the drawer.
        let onToday = wheels.element(boundBy: 0).value as? String == "Today" && calendar.isDate(date, inSameDayAs: Date())
        if !onToday { wheels.element(boundBy: 0).adjust(toPickerWheelValue: day) }
        if wheels.count == 4 {
            wheels.element(boundBy: 1).adjust(toPickerWheelValue: String(hour % 12 == 0 ? 12 : hour % 12))
            wheels.element(boundBy: 2).adjust(toPickerWheelValue: String(format: "%02d", minute))
            wheels.element(boundBy: 3).adjust(toPickerWheelValue: hour < 12 ? "AM" : "PM")
        } else {
            wheels.element(boundBy: 1).adjust(toPickerWheelValue: String(format: "%02d", hour))
            wheels.element(boundBy: 2).adjust(toPickerWheelValue: String(format: "%02d", minute))
        }
    }
}
