import XCTest

/// Walks every screen SWF-27 restyled — Settings, the edit sheet, Development, Log weight, sign-in
/// and onboarding — and attaches one screenshot per state, named `capture-<state>-<language>`. Not
/// part of any target: `capture-screens.sh` copies it into `BabyTabsUITests` for one run and removes
/// it. It queries by accessibility identifiers only, so it runs on the old and the new layout.
final class ScreenCaptureTests: E2ETestCase {
    func testCaptureScreens() async throws {
        let languages = (ProcessInfo.processInfo.environment["CAPTURE_LANGUAGES"] ?? "en").split(separator: ",").map(
            String.init)
        let stamp = Int(Date().timeIntervalSince1970)
        let email = "capture-ann-\(stamp)@example.com"

        // Ann and Bo share a household; Elsa has a bottle, a diaper, a sleep and a breastfeed today.
        let ann = API(baseURL: apiURL)
        try await ann.signUp(email: email, name: "Ann", test: self)
        try await ann.createHousehold()
        let baby = try await ann.addBaby("Elsa")
        let bo = API(baseURL: apiURL)
        try await bo.signUp(email: "capture-bo-\(stamp)@example.com", name: "Bo", test: self)
        try await bo.joinHousehold(code: try await ann.inviteCode())
        let now = Date()
        let sleep = try await ann.startSleep(babyId: baby)
        try await ann.stopSleep(eventId: sleep)
        try await ann.editEvent(
            sleep,
            ["startTime": iso(now.addingTimeInterval(-180 * 60)), "endTime": iso(now.addingTimeInterval(-120 * 60))])
        let feed = try await ann.startBreastfeed(babyId: baby, side: "left")
        try await ann.finishBreastfeed(eventId: feed)
        try await ann.editEvent(
            feed,
            [
                "segments": [
                    [
                        "side": "left", "startedAt": iso(now.addingTimeInterval(-100 * 60)),
                        "endedAt": iso(now.addingTimeInterval(-85 * 60)),
                    ],
                    [
                        "side": "right", "startedAt": iso(now.addingTimeInterval(-85 * 60)),
                        "endedAt": iso(now.addingTimeInterval(-70 * 60)),
                    ],
                ]
            ])
        _ = try await ann.logDiaper(babyId: baby, pee: true, poop: false, size: "small")
        try await ann.logBottle(babyId: baby, amountMl: 120)

        var app = launch()
        try signInToToday(app, email: email, baby: "Elsa")
        for (index, language) in languages.enumerated() {
            if index > 0 {
                // The account's language wins over `-babytabs-locale` once signed in.
                try await ann.setLanguage(language, name: "Ann")
                XCUIDevice.shared.press(.home)
                app.terminate()
                app = launch(locale: language, keepSession: true)
                waitForHome(app, baby: "Elsa")
            }
            captureSignedIn(app, language)
        }
        app.terminate()

        // Sign-in and onboarding, a new account per language.
        for language in languages {
            try await Task.sleep(for: .seconds(60))  // request-code: five a minute per IP
            app = launch(locale: language)
            captureOnboarding(app, language, email: "capture-new-\(language)-\(stamp)@example.com")
            app.terminate()
        }
    }

    // MARK: Signed in

    private func captureSignedIn(_ app: XCUIApplication, _ language: String) {
        // Settings
        openSettings(app)
        XCTAssertTrue(app.staticTexts["settingsHouseholdRowValue"].waitForExistence(timeout: 10))
        capture(app, "settings-home", language)
        app.buttons["settingsAccountRow"].tap()
        XCTAssertTrue(app.textFields["accountNameField"].waitForExistence(timeout: 10))
        capture(app, "account", language)
        goBack(app)

        app.buttons["settingsHouseholdRow"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["memberRow-Bo"].waitForExistence(timeout: 10))
        capture(app, "household", language)
        scroll(to: app.switches["trackSleepToggle"], in: app)
        capture(app, "household-tracking", language)
        scroll(to: app.buttons["deleteHouseholdButton"], in: app)
        capture(app, "household-danger", language)
        goBack(app)

        app.buttons["settingsBabiesRow"].tap()
        XCTAssertTrue(app.buttons["babyCard-Elsa"].waitForExistence(timeout: 10))
        capture(app, "babies", language)
        app.buttons["addBabyCard"].tap()
        XCTAssertTrue(app.textFields["babyNameField"].waitForExistence(timeout: 10))
        capture(app, "add-baby", language)
        goBack(app)
        app.buttons["babyCard-Elsa"].tap()
        XCTAssertTrue(app.buttons["swatch-sage"].waitForExistence(timeout: 10))
        capture(app, "edit-baby", language)
        goBack(app)
        goBack(app)
        goBack(app)

        // The edit sheet, one per kind: which kind a row is shows in the sheet it opens.
        let rows = app.descendants(matching: .any)["timeline"].buttons.matching(identifier: "timelineRow")
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 10), "no timeline")
        for index in 0..<min(rows.count, 4) {
            rows.element(boundBy: index).tap()
            XCTAssertTrue(app.buttons["editSaveButton"].waitForExistence(timeout: 10), "no edit sheet")
            let kind =
                if app.buttons["preset-120"].exists { "bottle" } else if app.buttons["diaper-pee-small"].exists {
                    "diaper"
                } else if app.datePickers["editStartPicker"].exists { "sleep" } else { "breastfeed" }
            capture(app, "edit-\(kind)", language)
            app.buttons["editCancelButton"].tap()
            XCTAssertTrue(app.buttons["editSaveButton"].waitForNonExistence(timeout: 10))
        }

        // Development
        let card = app.buttons["developmentCard"]
        XCTAssertTrue(card.waitForExistence(timeout: 10), "no development card")
        card.tap()
        XCTAssertTrue(app.staticTexts["nowSection"].waitForExistence(timeout: 15))
        capture(app, "development", language)
        app.swipeUp()
        app.swipeUp()
        capture(app, "development-later", language)
        goBack(app)

        // Log weight, from Charts' +
        app.buttons["trendsButton"].tap()
        let add = app.buttons["addWeightButton"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()
        type("4100", into: app.textFields["gramsField"])
        capture(app, "log-weight", language)
        app.buttons["saveButton"].tap()
        XCTAssertTrue(app.staticTexts["savedTitle"].waitForExistence(timeout: 10))
        capture(app, "log-weight-saved", language)
        XCTAssertTrue(app.staticTexts["savedTitle"].waitForNonExistence(timeout: 10))
        goBack(app)
        XCTAssertTrue(app.buttons["accountButton"].waitForExistence(timeout: 10))
    }

    // MARK: Signed out

    private func captureOnboarding(_ app: XCUIApplication, _ language: String, email: String) {
        let field = app.textFields["emailField"]
        type(email, into: field)
        capture(app, "signin-email", language)
        let before = codeCount(for: email)
        app.buttons["sendCodeButton"].tap()
        XCTAssertTrue(app.textFields["codeField"].waitForExistence(timeout: 15))
        capture(app, "signin-code", language)
        guard let code = try? code(for: email, after: before) else { return XCTFail("no code") }
        enterCode(app, code)

        // A new account's language is English: pick the one being captured.
        XCTAssertTrue(app.textFields["nameField"].waitForExistence(timeout: 15))
        app.segmentedControls["languagePicker"].buttons[language == "sv" ? "Svenska" : "English"].tap()
        type("Cia", into: app.textFields["nameField"])
        capture(app, "name", language)
        app.buttons["continueButton"].tap()

        XCTAssertTrue(app.buttons["createHouseholdButton"].waitForExistence(timeout: 15))
        capture(app, "household-choice", language)
        app.buttons["joinHouseholdButton"].tap()
        XCTAssertTrue(app.textFields["inviteCodeField"].waitForExistence(timeout: 10))
        app.textFields["inviteCodeField"].typeText("ABCD23")
        capture(app, "join", language)
        app.buttons["backButton"].tap()
        XCTAssertTrue(app.buttons["createHouseholdButton"].waitForExistence(timeout: 10))
        app.buttons["createHouseholdButton"].tap()

        XCTAssertTrue(app.textFields["babyNameField"].waitForExistence(timeout: 15))
        type("Liv\n", into: app.textFields["babyNameField"])
        capture(app, "add-your-baby", language)
        app.buttons["addBabyButton"].tap()
        XCTAssertTrue(app.staticTexts["inviteCode"].waitForExistence(timeout: 15))
        capture(app, "invite", language)
    }

    // MARK: Helpers

    private func capture(_ app: XCUIApplication, _ state: String, _ language: String) {
        // Let pushes, sheets and keyboards settle.
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        shot(app, "capture-\(state)-\(language)")
    }

    private func scroll(to element: XCUIElement, in app: XCUIApplication) {
        var tries = 0
        while !(element.exists && element.isHittable), tries < 8 {
            app.swipeUp(velocity: .slow)
            tries += 1
        }
    }

    private func iso(_ date: Date) -> String { date.formatted(Date.ISO8601FormatStyle()) }
}
