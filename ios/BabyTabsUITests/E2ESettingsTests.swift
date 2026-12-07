import XCTest

/// Settings against the local backend (I8). Each test signs in two or three times (API seed + UI),
/// so `ios/scripts/e2e-test.sh` runs them one at a time, a minute apart (request-code allows 5 per
/// minute per IP).
final class E2ESettingsTests: E2ETestCase {
    // AC1, AC2
    func testHomeAndAccount() async throws {
        let email = uniqueEmail("settings-account")
        let api = API(baseURL: apiURL)
        try await api.signUp(email: email, name: "Ann", test: self)
        try await api.createHousehold()
        _ = try await api.addBaby("Elsa")

        let app = launch(locale: "en")
        try signInToToday(app, email: email, baby: "Elsa")

        // AC1: identity and live counts.
        openSettings(app)
        XCTAssertEqual(app.staticTexts["settingsIdentityName"].label, "Ann")
        XCTAssertEqual(app.staticTexts["settingsIdentityEmail"].label, email)
        XCTAssertTrue(app.staticTexts["settingsHouseholdRowValue"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts["settingsHouseholdRowValue"].label, "1 members")
        XCTAssertEqual(app.staticTexts["settingsBabiesRowValue"].label, "1 babies")
        shot(app, "ac1-settings-home")

        // AC2: a new name, saved.
        app.buttons["settingsAccountRow"].tap()
        let nameField = app.textFields["accountNameField"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 10))
        XCTAssertEqual(nameField.value as? String, "Ann")
        nameField.tap()
        nameField.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 3) + "Annie\n")
        let save = app.buttons["saveAccountButton"]
        save.tap()
        // Disabled while the save runs.
        XCTAssertTrue(waitFor(save, "enabled == true", nil))
        // Back on Settings home, the identity row shows what the server saved.
        goBack(app)
        XCTAssertTrue(waitForLabel(app.staticTexts["settingsIdentityName"], "Annie"))
        app.buttons["settingsAccountRow"].tap()
        XCTAssertTrue(nameField.waitForExistence(timeout: 10))
        XCTAssertEqual(nameField.value as? String, "Annie")
        shot(app, "ac2-account-en")

        // AC2: Svenska re-labels the app as soon as the save comes back.
        app.segmentedControls["accountLanguagePicker"].buttons["Svenska"].tap()
        XCTAssertEqual(save.label, "Save", "relabelled before saving")
        save.tap()
        XCTAssertTrue(waitForLabel(save, "Spara"), save.label)
        XCTAssertEqual(app.buttons["logOutButton"].label, "Logga ut")
        shot(app, "ac2-account-sv")

        // AC2: Log out returns to sign-in.
        app.buttons["logOutButton"].tap()
        XCTAssertTrue(app.buttons["sendCodeButton"].waitForExistence(timeout: 15))
    }

    // AC3, AC4
    func testHouseholdMembersInviteAndDelete() async throws {
        let email = uniqueEmail("settings-household")
        let inviteCode = try await API(baseURL: apiURL).seedHousehold(email: email, name: "Ann", baby: "Elsa", test: self)
        let bo = API(baseURL: apiURL)
        try await bo.signUp(email: uniqueEmail("settings-household-bo"), name: "Bo", test: self)
        try await bo.joinHousehold(code: inviteCode)

        let app = launch(locale: "en")
        try signInToToday(app, email: email, baby: "Elsa")
        openSettings(app)
        XCTAssertTrue(waitForLabel(app.staticTexts["settingsHouseholdRowValue"], "2 members"))
        app.buttons["settingsHouseholdRow"].tap()

        // AC3: You and Admin on Ann, Remove on Bo.
        let annRow = app.descendants(matching: .any)["memberRow-Ann"]
        XCTAssertTrue(annRow.waitForExistence(timeout: 10))
        XCTAssertTrue(annRow.staticTexts["youTag"].exists)
        XCTAssertTrue(annRow.staticTexts["adminPill"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["memberRow-Bo"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["memberRow-Bo"].staticTexts["adminPill"].exists)
        shot(app, "ac3-household")
        scrollTo(app.buttons["deleteHouseholdButton"], in: app)
        XCTAssertTrue(app.buttons["leaveHouseholdButton"].isEnabled, "leave disabled with two members")
        XCTAssertFalse(app.buttons["deleteHouseholdButton"].isEnabled)
        XCTAssertTrue(app.staticTexts["deleteHelper"].exists)

        // AC4: remove Bo through the confirmation.
        scrollTo(app.buttons["removeMemberButton-Bo"], in: app)
        app.buttons["removeMemberButton-Bo"].tap()
        let confirmRemove = app.alerts.buttons["confirmRemoveMemberButton"].firstMatch
        XCTAssertTrue(confirmRemove.waitForExistence(timeout: 10))
        XCTAssertTrue(app.alerts.staticTexts["Remove Bo from this household?"].exists)
        shot(app, "ac4-remove-confirm")
        confirmRemove.tap()
        XCTAssertTrue(waitForGone(app.descendants(matching: .any)["memberRow-Bo"]), "Bo still listed")

        // AC3: rotate shows a new code; copy shows "Copied!".
        let code = app.staticTexts["inviteCode"]
        scrollTo(app.buttons["rotateCodeButton"], in: app)
        let oldCode = code.label
        XCTAssertEqual(oldCode, inviteCode)
        app.buttons["rotateCodeButton"].tap()
        XCTAssertTrue(waitFor(code, "label != %@", oldCode), "code not rotated")
        XCTAssertNotNil(code.label.wholeMatch(of: /[A-Z2-9]{4}-[A-Z2-9]{4}/), code.label)
        app.buttons["copyCodeButton"].tap()
        XCTAssertTrue(waitForLabel(app.buttons["copyCodeButton"], "Copied!"))

        // AC3: sole admin: Leave disabled with its helper, Delete enabled.
        scrollTo(app.buttons["deleteHouseholdButton"], in: app)
        XCTAssertFalse(app.buttons["leaveHouseholdButton"].isEnabled)
        XCTAssertTrue(app.staticTexts["leaveHelper"].exists)
        XCTAssertTrue(app.buttons["deleteHouseholdButton"].isEnabled)
        XCTAssertFalse(app.staticTexts["deleteHelper"].exists)
        shot(app, "ac3-household-sole-admin")

        app.buttons["deleteHouseholdButton"].tap()
        let confirmDelete = app.alerts.buttons["confirmDeleteHouseholdButton"].firstMatch
        XCTAssertTrue(confirmDelete.waitForExistence(timeout: 10))
        shot(app, "ac3-delete-confirm")
        confirmDelete.tap()
        XCTAssertTrue(app.buttons["createHouseholdButton"].waitForExistence(timeout: 15), "not on the household step")
        shot(app, "ac3-after-delete")
    }

    // AC5
    func testTrackingFollowsToToday() async throws {
        let email = uniqueEmail("settings-tracking")
        _ = try await API(baseURL: apiURL).seedHousehold(email: email, name: "Ann", baby: "Elsa", test: self)

        let app = launch(locale: "en")
        try signInToToday(app, email: email, baby: "Elsa")
        let sleepTile = app.descendants(matching: .any)["tile-sleep"]
        XCTAssertTrue(sleepTile.waitForExistence(timeout: 10))

        openSettings(app)
        app.buttons["settingsHouseholdRow"].tap()
        let sleep = app.switches["trackSleepToggle"]
        XCTAssertTrue(app.staticTexts["inviteCode"].waitForExistence(timeout: 10))
        scrollTo(sleep, in: app)
        XCTAssertEqual(sleep.value as? String, "1")
        flip(sleep)
        XCTAssertTrue(waitFor(sleep, "value == %@", "0"), "sleep still on")
        // The save finishes before the controls come back.
        XCTAssertTrue(waitFor(sleep, "enabled == true", nil))
        shot(app, "ac5-tracking")

        goBack(app)
        goBack(app)
        XCTAssertTrue(waitForGone(sleepTile), "Sleep tile still on Today")
        XCTAssertTrue(app.descendants(matching: .any)["tile-diaper"].exists)
        shot(app, "ac5-today-without-sleep")

        openSettings(app)
        app.buttons["settingsHouseholdRow"].tap()
        XCTAssertTrue(app.staticTexts["inviteCode"].waitForExistence(timeout: 10))
        scrollTo(sleep, in: app)
        flip(sleep)
        XCTAssertTrue(waitFor(sleep, "value == %@", "1"), "sleep still off")
        XCTAssertTrue(waitFor(sleep, "enabled == true", nil))
        goBack(app)
        goBack(app)
        XCTAssertTrue(sleepTile.waitForExistence(timeout: 10), "Sleep tile not back")
    }

    // AC6
    func testBabiesAddEditRemove() async throws {
        let email = uniqueEmail("settings-babies")
        _ = try await API(baseURL: apiURL).seedHousehold(email: email, name: "Ann", baby: "Elsa", test: self)

        let app = launch(locale: "en")
        try signInToToday(app, email: email, baby: "Elsa")
        openSettings(app)
        app.buttons["settingsBabiesRow"].tap()
        XCTAssertTrue(app.buttons["babyCard-Elsa"].waitForExistence(timeout: 10))

        // Add Maja.
        app.buttons["addBabyCard"].tap()
        type("Maja\n", into: app.textFields["babyNameField"])
        app.buttons["swatch-lavender"].tap()
        app.buttons["saveBabyButton"].tap()
        let maja = app.buttons["babyCard-Maja"]
        XCTAssertTrue(maja.waitForExistence(timeout: 15), "Maja not listed")
        shot(app, "ac6-babies-list")

        // She is in Today's baby switcher.
        goBack(app)
        goBack(app)
        let picker = app.buttons["babyPicker"]
        XCTAssertTrue(picker.waitForExistence(timeout: 15), "no baby switcher on Today")
        picker.tap()
        let option = app.buttons["babyOption-Maja"].exists ? app.buttons["babyOption-Maja"] : app.buttons["Maja"]
        XCTAssertTrue(option.waitForExistence(timeout: 10))
        app.tap() // close the menu
        XCTAssertTrue(app.buttons["accountButton"].waitForExistence(timeout: 10))

        // Edit: a new name and a due date.
        openSettings(app)
        app.buttons["settingsBabiesRow"].tap()
        XCTAssertTrue(maja.waitForExistence(timeout: 10))
        maja.tap()
        let name = app.textFields["babyNameField"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        XCTAssertEqual(name.value as? String, "Maja")
        name.tap()
        name.typeText(" B\n")
        app.buttons["addDueDateButton"].tap()
        XCTAssertTrue(app.buttons["removeDueDateButton"].waitForExistence(timeout: 5))
        shot(app, "ac6-edit-form")
        app.buttons["saveBabyButton"].tap()
        let renamed = app.buttons["babyCard-Maja B"]
        XCTAssertTrue(renamed.waitForExistence(timeout: 15), "rename not listed")

        // The due date came back from the server; clearing it saves an explicit null.
        renamed.tap()
        XCTAssertTrue(app.buttons["removeDueDateButton"].waitForExistence(timeout: 10), "due date not prefilled")
        app.buttons["removeDueDateButton"].tap()
        app.buttons["saveBabyButton"].tap()
        XCTAssertTrue(renamed.waitForExistence(timeout: 15))
        renamed.tap()
        XCTAssertTrue(app.buttons["addDueDateButton"].waitForExistence(timeout: 10), "due date not cleared")

        // Remove through the confirmation.
        scrollTo(app.buttons["removeBabyButton"], in: app)
        app.buttons["removeBabyButton"].tap()
        let confirm = app.alerts.buttons["confirmRemoveBabyButton"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        shot(app, "ac6-remove-confirm")
        confirm.tap()
        XCTAssertTrue(app.buttons["babyCard-Elsa"].waitForExistence(timeout: 15))
        XCTAssertTrue(waitForGone(renamed), "Maja B still listed")
    }

    // MARK: Helpers

    /// Taps a SwiftUI Toggle's switch, at the row's trailing edge (the label part doesn't toggle).
    private func flip(_ toggle: XCUIElement) {
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
    }

    private func waitFor(_ element: XCUIElement, _ format: String, _ argument: String?, timeout: TimeInterval = 10) -> Bool {
        let predicate = argument.map { NSPredicate(format: format, $0) } ?? NSPredicate(format: format)
        return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: element)], timeout: timeout) == .completed
    }

    private func waitForLabel(_ element: XCUIElement, _ label: String) -> Bool {
        waitFor(element, "label == %@", label)
    }

    private func waitForGone(_ element: XCUIElement) -> Bool {
        waitFor(element, "exists == false", nil)
    }
}
