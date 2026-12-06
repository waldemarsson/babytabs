import XCTest

/// Editing and deleting timeline entries against the local backend (I6). Two sign-ins per test:
/// `ios/scripts/e2e-test.sh` runs this class on its own, a minute after the class before it.
final class E2EEditTests: E2ETestCase {
    private static let stockholm = TimeZone(identifier: "Europe/Stockholm")!

    // AC1 (bottle), AC6, AC7, AC9
    func testEditABottleAndDeleteEvents() async throws {
        let email = uniqueEmail("edit")
        let api = API(baseURL: apiURL)
        try await api.signUp(email: email, name: "Ann", test: self)
        try await api.createHousehold()
        let baby = try await api.addBaby("Elsa")
        try await api.logVitaminD(babyId: baby)
        try await api.logBottle(babyId: baby, amountMl: 60)
        try await api.logBottle(babyId: baby, amountMl: 90)
        let app = launch()
        try signInToToday(app, email: email, baby: "Elsa")

        // AC1 + AC6: the sheet opens prefilled; Save needs a change; the new amount shows on Today.
        XCTAssertTrue(row(app, containing: "90 ml").waitForExistence(timeout: 10))
        row(app, containing: "90 ml").tap()
        let save = app.buttons["editSaveButton"]
        XCTAssertTrue(save.waitForExistence(timeout: 10), "no edit sheet")
        XCTAssertTrue(app.buttons["preset-90"].isSelected)
        XCTAssertFalse(save.isEnabled, "Save enabled with nothing changed")
        shot(app, "ac1-bottle-sheet")
        app.buttons["preset-120"].tap()
        XCTAssertTrue(save.isEnabled)
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 10), "sheet didn't close")
        XCTAssertTrue(row(app, containing: "120 ml").waitForExistence(timeout: 10), "new amount not on Today")
        XCTAssertFalse(row(app, containing: "90 ml").exists)
        shot(app, "ac6-today-after-edit")

        // AC7: the long-press menu asks first; Cancel keeps the row.
        row(app, containing: "120 ml").press(forDuration: 1.2)
        tapMenuDelete(app)
        let confirm = app.alerts.buttons["confirmDeleteButton"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "no confirmation")
        shot(app, "ac7-confirm-menu")
        app.alerts.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(row(app, containing: "120 ml").exists, "Cancel removed the row")
        row(app, containing: "120 ml").press(forDuration: 1.2)
        tapMenuDelete(app)
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(row(app, containing: "120 ml").waitForNonExistence(timeout: 10), "row still there after delete")

        // The sheet's Delete event.
        row(app, containing: "60 ml").tap()
        XCTAssertTrue(app.buttons["deleteEventButton"].waitForExistence(timeout: 10))
        app.buttons["deleteEventButton"].tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "no confirmation")
        shot(app, "ac7-confirm-sheet")
        confirm.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 10), "sheet didn't close")
        XCTAssertTrue(row(app, containing: "60 ml").waitForNonExistence(timeout: 10), "row still there after delete")

        // Vitamin D: no sheet, but the menu deletes it.
        // Not a button: it has no sheet.
        let dose = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'timelineRow' AND label CONTAINS %@", "drops")).firstMatch
        XCTAssertTrue(dose.waitForExistence(timeout: 10))
        dose.tap()
        XCTAssertFalse(save.waitForExistence(timeout: 2), "vitamin D opened an edit sheet")
        dose.press(forDuration: 1.2)
        tapMenuDelete(app)
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(dose.waitForNonExistence(timeout: 10), "dose still there after delete")
        shot(app, "ac7-today-after-deletes")
    }

    // AC1 (diaper, sleep, breastfeed), AC4, AC5
    func testSheetsSegmentErrorsAndServerRejection() async throws {
        let base = try sessionBase()
        let email = uniqueEmail("segments")
        let api = API(baseURL: apiURL)
        try await api.signUp(email: email, name: "Ann", test: self)
        try await api.createHousehold()
        let baby = try await api.addBaby("Elsa")
        _ = try await api.logDiaper(babyId: baby, pee: true, poop: false, size: "small")
        let sleep = try await api.startSleep(babyId: baby)
        try await api.stopSleep(eventId: sleep)
        try await api.editEvent(sleep, ["startTime": iso(base.addingTimeInterval(-120 * 60)), "endTime": iso(base.addingTimeInterval(-60 * 60))])
        let feed = try await api.startBreastfeed(babyId: baby, side: "left")
        try await api.finishBreastfeed(eventId: feed)
        try await api.editEvent(feed, ["segments": segments(from: base)])
        let app = launch()
        try signInToToday(app, email: email, baby: "Elsa")

        // AC1: each kind's sheet, prefilled.
        open(app, row: "Small Pee")
        XCTAssertTrue(app.buttons["diaper-pee-small"].isSelected)
        shot(app, "ac1-diaper-sheet")
        cancel(app)
        open(app, row: "1h")
        XCTAssertTrue(app.datePickers["editStartPicker"].exists && app.datePickers["editEndPicker"].exists)
        shot(app, "ac1-sleep-sheet")
        cancel(app)
        open(app, row: "L15/R15")
        let summary = app.staticTexts["segmentSummary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        XCTAssertTrue(summary.label.hasSuffix("30 min · L15/R15"), summary.label)
        shot(app, "ac1-breastfeed-sheet")

        // AC4: each rule, with Save disabled.
        let error = app.staticTexts["segmentError"]
        app.buttons["removeSegment-1"].tap()
        app.buttons["removeSegment-0"].tap()
        expectError(app, "A session needs at least one segment. Delete the event instead.", shot: "ac4-empty")
        cancel(app)

        open(app, row: "L15/R15")
        app.buttons["addSegmentButton"].tap()
        expectError(app, "Segment 3 needs both a start and an end.", shot: "ac4-incomplete")
        for _ in 0..<18 { app.buttons["addSegmentButton"].tap() }
        app.swipeUp()
        app.swipeUp()
        expectError(app, "A session can have at most 20 segments.", shot: "ac4-over-max")
        cancel(app)

        open(app, row: "L15/R15")
        setHour(app, picker: "segmentEnd-0", to: base.addingTimeInterval(-3600))
        expectError(app, "Segment 1 ends before it starts.", shot: "ac4-ends-before-start")
        cancel(app)

        open(app, row: "L15/R15")
        setHour(app, picker: "segmentStart-1", to: base.addingTimeInterval(20 * 60 - 3600))
        expectError(app, "Segment 2 starts before the previous one ends.", shot: "ac4-overlapping")
        cancel(app)
        XCTAssertFalse(error.exists)

        // AC5: yesterday's session, the baby now born today: the server's date-range rule answers.
        let yesterday = try await api.startBreastfeed(babyId: baby, side: "right")
        try await api.finishBreastfeed(eventId: yesterday)
        try await api.editEvent(yesterday, ["segments": segments(from: base.addingTimeInterval(-24 * 3600))])
        try await api.updateBaby(baby, name: "Elsa", birthDate: API.stockholmDate(daysAgo: 0))
        app.buttons["previousDayButton"].tap()
        open(app, row: "L15/R15")
        app.segmentedControls["segmentSide-0"].buttons["Right"].tap()
        let save = app.buttons["editSaveButton"]
        XCTAssertTrue(save.isEnabled)
        save.tap()
        let message = app.staticTexts["errorMessage"]
        XCTAssertTrue(message.waitForExistence(timeout: 10), "no server message")
        XCTAssertTrue(message.label.contains("must fall between the baby's birth date and today"), message.label)
        XCTAssertTrue(save.isEnabled, "edits not kept for a retry")
        shot(app, "ac5-server-rejection")
    }

    // MARK: Helpers

    /// Three hours ago on the minute, so the sessions sit earlier today (needs 03:00 Stockholm).
    private func sessionBase() throws -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Self.stockholm
        let base = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 / 600).rounded(.down) * 600 - 3 * 3600)
        guard calendar.isDate(base, inSameDayAs: Date()), calendar.component(.hour, from: base) >= 1 else {
            throw XCTSkip("Runs from 04:00 Stockholm time")
        }
        return base
    }

    /// Left for 15 minutes, a 5-minute pause, right for 15.
    private func segments(from start: Date) -> [[String: Any]] {
        [
            ["side": "left", "startedAt": iso(start), "endedAt": iso(start.addingTimeInterval(15 * 60))],
            ["side": "right", "startedAt": iso(start.addingTimeInterval(20 * 60)), "endedAt": iso(start.addingTimeInterval(35 * 60))],
        ]
    }

    private func iso(_ date: Date) -> String { date.formatted(Date.ISO8601FormatStyle()) }

    private func row(_ app: XCUIApplication, containing text: String) -> XCUIElement {
        app.descendants(matching: .any)["timeline"].buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func open(_ app: XCUIApplication, row text: String) {
        let row = row(app, containing: text)
        XCTAssertTrue(row.waitForExistence(timeout: 10), "no row \(text)")
        row.tap()
        XCTAssertTrue(app.buttons["editSaveButton"].waitForExistence(timeout: 10), "no edit sheet for \(text)")
    }

    private func cancel(_ app: XCUIApplication) {
        app.buttons["editCancelButton"].tap()
        XCTAssertTrue(app.buttons["editSaveButton"].waitForNonExistence(timeout: 10), "sheet didn't close")
    }

    private func tapMenuDelete(_ app: XCUIApplication) {
        let delete = app.buttons["deleteRowButton"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5), "no context menu")
        // The menu's items only take a tap once its opening animation has settled.
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        delete.tap()
        // A tap during the menu's animation is sometimes dropped: one more try.
        if !delete.waitForNonExistence(timeout: 3) { delete.tap() }
        XCTAssertTrue(delete.waitForNonExistence(timeout: 5), "context menu still open")
    }

    private func expectError(_ app: XCUIApplication, _ text: String, shot name: String) {
        let error = app.staticTexts["segmentError"]
        XCTAssertTrue(error.waitForExistence(timeout: 5), "no segment error")
        XCTAssertEqual(error.label, text)
        XCTAssertFalse(app.buttons["editSaveButton"].isEnabled, "Save enabled with a segment error")
        shot(app, name)
    }

    /// Moves a compact picker's hour to `date`'s Stockholm hour, keeping its day and minute.
    private func setHour(_ app: XCUIApplication, picker identifier: String, to date: Date) {
        let picker = app.datePickers[identifier]
        XCTAssertTrue(picker.waitForExistence(timeout: 5), "no picker \(identifier)")
        // The compact picker's second button is its time.
        picker.buttons.element(boundBy: picker.buttons.count - 1).tap()
        let wheels = app.pickerWheels
        XCTAssertTrue(wheels.firstMatch.waitForExistence(timeout: 5), "no time wheels")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Self.stockholm
        let hour = calendar.component(.hour, from: date)
        if wheels.count == 3 {
            wheels.element(boundBy: 0).adjust(toPickerWheelValue: String(hour % 12 == 0 ? 12 : hour % 12))
            wheels.element(boundBy: 2).adjust(toPickerWheelValue: hour < 12 ? "AM" : "PM")
        } else {
            wheels.element(boundBy: 0).adjust(toPickerWheelValue: String(format: "%02d", hour))
        }
        // Close the popover.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
        XCTAssertTrue(wheels.firstMatch.waitForNonExistence(timeout: 5), "time wheels still open")
    }
}
