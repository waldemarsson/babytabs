import XCTest

/// Breastfeeding against the local backend (I5). Two sign-ins per test (API sign-up, app sign-in):
/// request-code allows 5 per minute per IP, so `ios/scripts/e2e-test.sh` runs this class on its own,
/// and the first test's waits keep the three tests' codes apart.
final class E2EBreastfeedTests: E2ETestCase {
    /// Long enough on a side that its closed minutes round to at least 1, so the totals check
    /// compares real numbers (spec D3).
    private static let sideTime: TimeInterval = 70

    // AC1–AC5: start on the suggested side, switch, pause, resume, finish; the confirmation and the
    // Today row carry the finished event's own numbers, which the PWA renders verbatim.
    func test1StartSwitchPauseResumeFinish() async throws {
        let email = uniqueEmail("breast")
        let api = API(baseURL: apiURL)
        try await api.signUp(email: email, name: "Ann", test: self)
        try await api.createHousehold()
        let nova = try await api.addBaby("Nova")
        // One finished session, so the recommendation has something to go on.
        try await api.finishBreastfeed(eventId: try await api.startBreastfeed(babyId: nova, side: "left"))
        let suggested = try await api.breastRecommendation(babyId: nova) ?? "left"
        let other = suggested == "left" ? "right" : "left"
        let app = launch()
        try signInToToday(app, email: email, baby: "Nova")

        // AC1: the suggestion, its side first.
        let tile = app.buttons["tile-feed"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        tile.tap()
        let banner = app.staticTexts["suggestionBanner"]
        XCTAssertTrue(banner.waitForExistence(timeout: 10), "no suggestion banner")
        XCTAssertEqual(banner.label, "Suggested start: \(suggested.capitalized)")
        let first = app.buttons[startButton(suggested)], second = app.buttons[startButton(other)]
        XCTAssertTrue(first.exists && second.exists)
        XCTAssertLessThan(first.frame.minX, second.frame.minX, "suggested side isn't first")
        XCTAssertTrue(app.buttons["bottleOption"].exists)
        shot(app, "ac1-feed-suggestion")

        // AC2: start → running on that side in the same sheet, a ticking timer, nothing banked.
        first.tap()
        let value = app.staticTexts["currentSideValue"]
        XCTAssertTrue(value.waitForExistence(timeout: 10), "no running view")
        XCTAssertTrue(app.descendants(matching: .any)["logSheet"].exists, "the running view left the sheet")
        XCTAssertTrue(value.label.hasPrefix("\(suggested.capitalized) · 00:0"), value.label)
        XCTAssertTrue(header(app).label.contains("Total 0 min"), header(app).label)
        let started = value.label
        XCTAssertTrue(waitForChange(value, from: started), "timer isn't ticking")
        shot(app, "ac2-start")

        // AC3: switch → the first side's closed minutes in "This session", a fresh timer.
        idle(Self.sideTime)
        app.buttons["switchSideButton"].tap()
        XCTAssertTrue(waitForPrefix(value, "\(other.capitalized) · 00:0"), value.label)
        let afterSwitch = try await lastFeed(api, nova)
        let firstSideMinutes = afterSwitch["\(suggested)Minutes"] as? Int ?? 0
        XCTAssertGreaterThanOrEqual(firstSideMinutes, 1)
        XCTAssertTrue(app.descendants(matching: .any)["sessionRow-\(suggested)"].label.contains("\(firstSideMinutes) min"))
        shot(app, "ac3-switch")

        // AC4: pause → banked minutes on the paused card, no Switch; resume → same side, new timer.
        app.buttons["pauseButton"].tap()
        let label = app.staticTexts["currentSideLabel"]
        XCTAssertTrue(waitForLabel(label, "Paused"), label.label)
        XCTAssertTrue(app.buttons["resumeButton"].exists)
        XCTAssertFalse(app.buttons["switchSideButton"].exists, "Switch shows while paused")
        let paused = try await lastFeed(api, nova)
        XCTAssertEqual(paused["isPaused"] as? Bool, true)
        XCTAssertEqual(value.label, "\(other.capitalized) · \(paused["\(other)Minutes"] as? Int ?? -1) min")
        let pausedValue = value.label
        idle(1.5)
        XCTAssertEqual(value.label, pausedValue, "the paused card ticks")
        shot(app, "ac4-pause")
        app.buttons["resumeButton"].tap()
        XCTAssertTrue(waitForLabel(label, "Current side"), label.label)
        XCTAssertTrue(value.label.hasPrefix("\(other.capitalized) · 00:0"), value.label)
        XCTAssertTrue(app.buttons["switchSideButton"].exists)
        shot(app, "ac4-resume")

        // AC5: finish → the finished event's totals, here and on Today.
        idle(Self.sideTime)
        app.buttons["finishButton"].tap()
        let saved = app.staticTexts["savedTitle"]
        XCTAssertTrue(saved.waitForExistence(timeout: 10), "no Saved confirmation")
        XCTAssertEqual(saved.label, "Feed logged")
        let event = try await newestBreastfeed(api, nova)
        let left = event["leftMinutes"] as? Int ?? -1, right = event["rightMinutes"] as? Int ?? -1
        let duration = event["durationMinutes"] as? Int ?? -1
        XCTAssertGreaterThanOrEqual(left, 1)
        XCTAssertGreaterThanOrEqual(right, 1)
        XCTAssertEqual(duration, left + right)
        let expected = Self.description(duration: duration, left: left, right: right)
        XCTAssertEqual(app.staticTexts["savedSubtitle"].label, expected)
        shot(app, "ac5-saved")
        XCTAssertTrue(saved.waitForNonExistence(timeout: 10), "sheet didn't close")
        XCTAssertTrue(tile.waitForExistence(timeout: 10), "didn't return to Today")
        // A finished row is a button since I6 (it opens the edit sheet).
        let row = app.descendants(matching: .any)["timeline"].buttons.matching(NSPredicate(format: "label CONTAINS %@", expected)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "no Today row reading \(expected)")
        shot(app, "ac5-today-row")
        print("E2E-BREASTFEED-ENTRY email=\(email) baby=\(nova) expected=\(expected)")
    }

    // AC6, AC7, AC8: a session started through the API (the PWA's call) runs on Today; every entry
    // point opens it; a change made elsewhere shows with its message; one started in the app reads
    // back from /today.
    func test2SessionStartedElsewhere() async throws {
        let email = uniqueEmail("breast-pwa")
        let api = API(baseURL: apiURL)
        try await api.signUp(email: email, name: "Ann", test: self)
        try await api.createHousehold()
        let elsa = try await api.addBaby("Elsa")
        let eventId = try await api.startBreastfeed(babyId: elsa, side: "left")
        let app = launch()
        try signInToToday(app, email: email, baby: "Elsa")

        // AC6: running on Today (LIVE row, filled card); the Feed card opens its drawer.
        let runningRow = app.buttons["runningBreastfeedRow"]
        let tile = app.buttons["tile-feed"]
        XCTAssertTrue(runningRow.waitForExistence(timeout: 10), "API breastfeed not shown as running")
        XCTAssertTrue(runningRow.label.contains("LIVE"), runningRow.label)
        XCTAssertTrue(tile.label.contains("Left"), tile.label)
        shot(app, "ac6-pwa-started-running")
        tile.tap()
        let value = app.staticTexts["currentSideValue"]
        XCTAssertTrue(value.waitForExistence(timeout: 10), "card didn't open the drawer")
        XCTAssertTrue(value.label.hasPrefix("Left · "), value.label)
        shot(app, "ac6-tile-opens-running")
        dismissSheet(app)

        // AC7 (SWF-25 AC4): closing leaves it running; the bar and the LIVE row reopen the same
        // session.
        XCTAssertTrue(value.waitForNonExistence(timeout: 10), "drawer didn't close")
        app.buttons["quickAction-breastfeed"].tap()
        XCTAssertTrue(value.waitForExistence(timeout: 10), "the bar didn't open the drawer")
        XCTAssertTrue(app.descendants(matching: .any)["runningDrawer"].exists)
        XCTAssertTrue(value.label.hasPrefix("Left · "), value.label)
        shot(app, "drawer-breastfeed-running")
        dismissSheet(app)
        XCTAssertTrue(runningRow.waitForExistence(timeout: 10), "no running breastfeed row")
        shot(app, "ac7-running-row")
        runningRow.tap()
        XCTAssertTrue(value.waitForExistence(timeout: 10), "running row didn't open the running screen")

        // AC6: the app switches the PWA's session.
        app.buttons["switchSideButton"].tap()
        XCTAssertTrue(waitForPrefix(value, "Right · 00:0"), value.label)
        let switched = try await lastFeed(api, elsa)
        XCTAssertEqual(switched["currentSide"] as? String, "right")

        // AC8: paused on the PWA while this screen shows it running.
        try await api.breastfeed("pause", eventId: eventId)
        app.buttons["switchSideButton"].tap()
        let error = app.staticTexts["errorMessage"]
        XCTAssertTrue(error.waitForExistence(timeout: 10))
        XCTAssertEqual(error.label, "This feed changed on another device.")
        XCTAssertEqual(app.staticTexts["currentSideLabel"].label, "Paused")
        XCTAssertTrue(app.buttons["resumeButton"].exists)
        shot(app, "ac8-changed-elsewhere")

        // AC6: the app finishes it, for both clients.
        app.buttons["finishButton"].tap()
        XCTAssertTrue(app.staticTexts["savedTitle"].waitForExistence(timeout: 10))
        let finished = try await lastFeed(api, elsa)
        XCTAssertEqual(finished["isActive"] as? Bool, false)
        XCTAssertTrue(app.staticTexts["savedTitle"].waitForNonExistence(timeout: 15), "drawer didn't close")
        XCTAssertFalse(runningRow.exists, "row still running after finish")

        // AC6 (SWF-25 AC4): started from the bar's drawer, active on /today with the same side.
        app.buttons["quickAction-breastfeed"].tap()
        let start = app.buttons["startLeftButton"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["bottleOption"].exists, "the bar's drawer offers Bottle")
        shot(app, "drawer-breastfeed-start")
        start.tap()
        XCTAssertTrue(waitForPrefix(value, "Left · 00:0"), value.label)
        let fromApp = try await lastFeed(api, elsa)
        XCTAssertEqual(fromApp["isActive"] as? Bool, true)
        XCTAssertEqual(fromApp["currentSide"] as? String, "left")
        shot(app, "ac6-app-started")
    }

    // AC10: the running screen in Swedish.
    func test3SwedishRunningScreen() async throws {
        let email = uniqueEmail("breast-sv")
        let api = API(baseURL: apiURL)
        try await api.signUp(email: email, name: "Ann", test: self)
        try await api.setLanguage("sv", name: "Ann")
        try await api.createHousehold()
        let maja = try await api.addBaby("Maja")
        let eventId = try await api.startBreastfeed(babyId: maja, side: "right")
        try await api.breastfeed("switch", eventId: eventId)
        let app = launch(locale: "sv")
        try signInToToday(app, email: email, baby: "Maja")
        let tile = app.buttons["tile-feed"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        tile.tap()
        let value = app.staticTexts["currentSideValue"]
        XCTAssertTrue(value.waitForExistence(timeout: 10))
        XCTAssertTrue(value.label.hasPrefix("Vänster · "), value.label)
        XCTAssertTrue(header(app).label.contains("Ammar"), header(app).label)
        XCTAssertEqual(app.staticTexts["currentSideLabel"].label, "Nuvarande sida")
        XCTAssertTrue(app.buttons["switchSideButton"].label.contains("Byt till höger"), app.buttons["switchSideButton"].label)
        shot(app, "ac10-swedish-running")
    }

    // MARK: Helpers

    private func startButton(_ side: String) -> String { side == "left" ? "startLeftButton" : "startRightButton" }

    private func header(_ app: XCUIApplication) -> XCUIElement { app.descendants(matching: .any)["breastfeedHeader"] }

    /// The timeline's "18 min · R10/L8" in English: the larger side first, a tie to the left.
    static func description(duration: Int, left: Int, right: Int) -> String {
        let hours = duration / 60, minutes = duration % 60
        let total = hours == 0 ? "\(minutes) min" : minutes == 0 ? "\(hours)h" : String(format: "%dh %02dm", hours, minutes)
        let sides = left >= right ? "L\(left)/R\(right)" : "R\(right)/L\(left)"
        return "\(total) · \(sides)"
    }

    private func lastFeed(_ api: API, _ babyId: String) async throws -> [String: Any] {
        try await api.today(babyId: babyId)["lastFeed"] as? [String: Any] ?? [:]
    }

    /// The newest breastfeed's `detail` on today's (or, just past midnight, yesterday's) list.
    private func newestBreastfeed(_ api: API, _ babyId: String) async throws -> [String: Any] {
        for daysAgo in [0, 1] {
            let events = try await api.events(babyId: babyId, date: API.stockholmDate(daysAgo: daysAgo))
            if let detail = events.lazy.compactMap({ $0["detail"] as? [String: Any] }).first(where: { $0["kind"] as? String == "breastfeed" }) {
                return detail
            }
        }
        XCTFail("no breastfeed event")
        return [:]
    }

    private func idle(_ seconds: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    private func poll(_ timeout: TimeInterval = 10, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            idle(0.25)
        }
        return condition()
    }

    private func waitForChange(_ element: XCUIElement, from label: String) -> Bool { poll { element.label != label } }

    private func waitForPrefix(_ element: XCUIElement, _ prefix: String) -> Bool { poll { element.exists && element.label.hasPrefix(prefix) } }

    private func waitForLabel(_ element: XCUIElement, _ label: String) -> Bool { poll { element.exists && element.label == label } }
}
