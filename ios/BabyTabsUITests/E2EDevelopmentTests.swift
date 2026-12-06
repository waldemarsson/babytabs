import XCTest

/// I8b against the local backend: the Development screen, leap marks, the due-date fallback and
/// Today's development card. A baby born 30 days ago with no due date is on day 30: week 4, and
/// leap 1 (days 28–32) ongoing since two days.
final class E2EDevelopmentTests: E2ETestCase {
    // AC4, AC5, AC6 (card → screen), AC7
    func testDevelopmentScreenMarksAndDueDate() async throws {
        let email = uniqueEmail("development")
        let api = API(baseURL: apiURL)
        try await api.signUp(email: email, name: "Ann", test: self)
        try await api.createHousehold()
        let birthDate = API.stockholmDate(daysAgo: 30)
        _ = try await api.addBaby("Elsa", birthDate: birthDate)

        let app = launch(locale: "en")
        try signInToToday(app, email: email, baby: "Elsa")

        // AC6: the card under the header, with the week note and the leap line.
        let card = app.buttons["developmentCard"]
        XCTAssertTrue(card.waitForExistence(timeout: 15), "no development card")
        XCTAssertTrue(waitFor(card, "label CONTAINS %@", "Week 4"), card.label)
        XCTAssertTrue(card.label.contains("Leap 1 · Started 2 days ago"), card.label)
        shot(app, "ac6-today-card")
        card.tap()

        // AC4: fallback note, Now with the week note and leap 1, Coming up, Earlier.
        let fallback = app.descendants(matching: .any)["birthDateFallback"]
        XCTAssertTrue(fallback.waitForExistence(timeout: 15), "no fallback note")
        XCTAssertTrue(app.staticTexts["nowSection"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["currentNote-week4"].exists)
        XCTAssertEqual(app.staticTexts["leapStatus-1"].label, "Happening now")
        XCTAssertTrue(app.staticTexts["upcomingSection"].exists)
        XCTAssertTrue(app.staticTexts["pastSection"].exists)
        XCTAssertTrue(app.staticTexts["sourceNote"].exists)
        shot(app, "ac4-development-en")
        let rangeFromBirth = app.staticTexts["leapRange-1"].label

        // AC5: one action cycles started → done → cleared, with who marked it.
        let action = app.buttons["leapAction-1"]
        let status = app.staticTexts["leapStatus-1"]
        XCTAssertEqual(action.label, "Mark as started")
        scrollTo(action, in: app)
        action.tap()
        XCTAssertTrue(waitFor(status, "label == %@", "In progress"), status.label)
        XCTAssertTrue(waitFor(action, "label == %@", "Mark as done"))
        XCTAssertEqual(app.staticTexts["leapMarkedBy-1"].label, "Marked by Ann")
        XCTAssertTrue(waitFor(action, "enabled == true", nil))
        shot(app, "ac5-in-progress")

        scrollTo(action, in: app)
        action.tap()
        XCTAssertTrue(waitFor(status, "label == %@", "Done"), status.label)
        XCTAssertTrue(waitFor(action, "label == %@", "Clear"))
        XCTAssertEqual(app.staticTexts["leapMarkedBy-1"].label, "Marked by Ann")
        XCTAssertTrue(waitFor(action, "enabled == true", nil))
        // Completed leaps move to Earlier.
        scrollTo(app.descendants(matching: .any)["leapCard-1"], in: app)
        shot(app, "ac5-completed")

        scrollTo(action, in: app)
        action.tap()
        XCTAssertTrue(waitFor(status, "label == %@", "Happening now"), status.label)
        XCTAssertTrue(waitFor(action, "label == %@", "Mark as started"))
        XCTAssertTrue(waitFor(app.staticTexts["leapMarkedBy-1"], "exists == false", nil), "Marked by still shown")

        // AC7: "Add a due date" opens Edit baby; a due date a week after the birth date moves
        // every date a week later and the fallback goes.
        let addDueDate = app.buttons["developmentAddDueDateButton"]
        scrollTo(addDueDate, in: app)
        addDueDate.tap()
        XCTAssertTrue(app.textFields["babyNameField"].waitForExistence(timeout: 15), "no Edit baby")
        app.buttons["addDueDateButton"].tap()
        try pickDueDate(app, daysAfter: birthDate, 7)
        shot(app, "ac7-edit-baby-due-date")
        app.buttons["saveBabyButton"].tap()

        XCTAssertTrue(waitFor(fallback, "exists == false", nil, timeout: 15), "fallback still shown")
        XCTAssertTrue(app.descendants(matching: .any)["currentNote-week3"].waitForExistence(timeout: 10), "dates did not shift")
        XCTAssertNotEqual(app.staticTexts["leapRange-1"].label, rangeFromBirth)
        XCTAssertEqual(app.staticTexts["leapStatus-1"].label, "Coming up")
        shot(app, "ac7-development-with-due-date")

        // Back on Today, the card counts from the due date too.
        goBack(app)
        XCTAssertTrue(waitFor(card, "label CONTAINS %@", "Week 3"), card.label)
        XCTAssertTrue(card.label.contains("Leap 1 · Starts in 5 days"), card.label)
    }

    // AC4 (sv), AC6 (tracking off)
    func testSwedishScreenAndTrackingOff() async throws {
        let email = uniqueEmail("development-sv")
        let api = API(baseURL: apiURL)
        try await api.signUp(email: email, name: "Ann", test: self)
        try await api.createHousehold()
        _ = try await api.addBaby("Elsa", birthDate: API.stockholmDate(daysAgo: 30))
        try await api.setLanguage("sv", name: "Ann")

        let app = launch(locale: "sv")
        try signInToToday(app, email: email, baby: "Elsa")
        let card = app.buttons["developmentCard"]
        XCTAssertTrue(card.waitForExistence(timeout: 15), "no development card")
        XCTAssertTrue(waitFor(card, "label CONTAINS %@", "Vecka 4"), card.label)
        XCTAssertTrue(card.label.contains("Språng 1 · Började för 2 dagar sedan"), card.label)
        card.tap()

        XCTAssertTrue(app.staticTexts["nowSection"].waitForExistence(timeout: 15))
        XCTAssertEqual(app.staticTexts["nowSection"].label, "Nu")
        XCTAssertEqual(app.staticTexts["leapStatus-1"].label, "Pågår nu")
        XCTAssertEqual(app.buttons["leapAction-1"].label, "Markera som påbörjat")
        shot(app, "ac4-development-sv")
        goBack(app)

        // AC6: tracking off (another caregiver, through the API) hides the card and the button.
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        try await api.setDevelopmentTracking(false)
        pullToRefresh(app)
        XCTAssertTrue(waitFor(card, "exists == false", nil, timeout: 15), "card still on Today")
        XCTAssertFalse(app.buttons["roundLink-development"].exists)
        shot(app, "ac6-today-without-card")
    }

    // MARK: Helpers

    /// The compact due-date picker: opens its calendar and taps the day `days` after `date`.
    private func pickDueDate(_ app: XCUIApplication, daysAfter date: String, _ days: Int) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let parts = date.split(separator: "-").compactMap { Int($0) }
        let start = try XCTUnwrap(calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])))
        let target = try XCTUnwrap(calendar.date(byAdding: .day, value: days, to: start))
        let picker = app.datePickers["dueDatePicker"].firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 10), "no due date picker")
        picker.tap()

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "MMMM"
        let month = formatter.string(from: target), dayNumber = calendar.component(.day, from: target)
        // Day buttons read "Sunday, 13 December" or "Sunday, December 13" by the simulator's region.
        let wanted = "\(month) \(dayNumber)|\(dayNumber) \(month)"
        // The calendar opens on the selected (birth) date's month; the target may be in the next.
        let day = app.buttons.matching(NSPredicate(format: "label MATCHES %@", ".*\\b(\(wanted))\\b.*")).firstMatch
        if !day.waitForExistence(timeout: 5) {
            app.buttons["Next Month"].tap()
        }
        XCTAssertTrue(day.waitForExistence(timeout: 5), "no \(wanted) in the calendar:\n\(app.debugDescription)")
        day.tap()
        app.buttons["PopoverDismissRegion"].tap()
    }

    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        var tries = 0
        while !element.isHittable, tries < 15 {
            // Above the visible area: scroll back up; otherwise down the list.
            if element.exists, element.frame.maxY < app.frame.height * 0.2 {
                app.swipeDown(velocity: .slow)
            } else {
                app.swipeUp(velocity: .slow)
            }
            tries += 1
        }
    }

    private func waitFor(_ element: XCUIElement, _ format: String, _ argument: String?, timeout: TimeInterval = 10) -> Bool {
        let predicate = argument.map { NSPredicate(format: format, $0) } ?? NSPredicate(format: format)
        return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: element)], timeout: timeout) == .completed
    }
}
