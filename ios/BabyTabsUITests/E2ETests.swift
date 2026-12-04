import XCTest

/// Sign-in and onboarding against the local backend. Run with `ios/scripts/e2e-test.sh`, which runs
/// these serially and `E2ERateLimitTests` last.
final class E2ETests: E2ETestCase {
    private static let invalidCode = "That code is invalid or has expired. Request a new one if it has been a while."

    // AC1, AC5, AC10 (name step in English)
    func testFullCreateFlow() throws {
        let app = launch(locale: "en")
        let email = uniqueEmail("create")
        type(email, into: app.textFields["emailField"])
        shot(app, "01-sign-in")
        let before = codeCount(for: email)
        app.buttons["sendCodeButton"].tap()
        XCTAssertTrue(app.textFields["codeField"].waitForExistence(timeout: 15))
        shot(app, "02-check-email")

        // AC5: one wrong code first; the field stays editable and the right code still works.
        let code = try code(for: email, after: before)
        let wrong = String((Int(code)! + 1) % 1_000_000).leftPadded(to: 6)
        enterCode(app, wrong)
        let error = app.staticTexts["errorMessage"]
        XCTAssertTrue(error.waitForExistence(timeout: 15))
        XCTAssertEqual(error.label, Self.invalidCode)
        XCTAssertTrue(app.textFields["codeField"].isEnabled)
        shot(app, "02b-wrong-code")
        enterCode(app, code)

        // A new account's server language is English, so the app switches to it here.
        XCTAssertTrue(app.textFields["nameField"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.segmentedControls["languagePicker"].buttons["English"].isSelected)
        type("Ann", into: app.textFields["nameField"])
        shot(app, "03-name")
        app.buttons["continueButton"].tap()

        XCTAssertTrue(app.buttons["createHouseholdButton"].waitForExistence(timeout: 15))
        shot(app, "04-household")
        app.buttons["createHouseholdButton"].tap()

        XCTAssertTrue(app.textFields["babyNameField"].waitForExistence(timeout: 15))
        addBaby(app, "Elsa", screenshot: "05-add-baby")

        let inviteCode = app.staticTexts["inviteCode"]
        XCTAssertTrue(inviteCode.waitForExistence(timeout: 15))
        XCTAssertNotNil(inviteCode.label.wholeMatch(of: /[A-Z2-9]{4}-[A-Z2-9]{4}/), inviteCode.label)
        shot(app, "06-invite")
        app.buttons["skipButton"].tap()

        waitForHome(app, baby: "Elsa")
        XCTAssertEqual(app.staticTexts["homeUserName"].label, "Signed in as Ann")
        shot(app, "07-home")
    }

    // AC2
    func testJoinWithInviteCode() async throws {
        let inviteCode = try await API(baseURL: apiURL).seedHousehold(email: uniqueEmail("join-a"), name: "Ann", baby: "Maja", test: self)

        let app = launch(locale: "en")
        try signIn(app, email: uniqueEmail("join-b"))
        enterName(app, "Bo")
        app.buttons["joinHouseholdButton"].tap()
        type(inviteCode.lowercased(), into: app.textFields["inviteCodeField"])
        XCTAssertEqual(app.textFields["inviteCodeField"].value as? String, inviteCode.replacingOccurrences(of: "-", with: ""))
        shot(app, "join-filled")
        app.buttons["joinButton"].tap()

        waitForHome(app, baby: "Maja")
        XCTAssertEqual(app.staticTexts["homeUserName"].label, "Signed in as Bo")
        shot(app, "join-home")
    }

    // AC3
    func testRestartKeepsSessionAndSignOutClearsIt() throws {
        var app = launch(locale: "en")
        try signIn(app, email: uniqueEmail("restart"))
        app.segmentedControls["languagePicker"].buttons["Svenska"].tap()
        XCTAssertEqual(app.buttons["continueButton"].label, "Fortsätt")
        enterName(app, "Cia")
        app.buttons["createHouseholdButton"].tap()
        XCTAssertTrue(app.textFields["babyNameField"].waitForExistence(timeout: 15))
        addBaby(app, "Liv", color: "lavender")
        XCTAssertTrue(app.buttons["skipButton"].waitForExistence(timeout: 15))
        app.buttons["skipButton"].tap()
        waitForHome(app, baby: "Liv")

        // A real swipe-away backgrounds the app first.
        XCUIDevice.shared.press(.home)
        app.terminate()
        // Pinned to English for this launch: the account's Swedish must still win.
        app = launch(locale: "en", keepSession: true)
        waitForHome(app, baby: "Liv")
        XCTAssertEqual(app.buttons["logOutButton"].label, "Logga ut")
        XCTAssertEqual(app.staticTexts["homeUserName"].label, "Inloggad som Cia")
        shot(app, "restart-home-sv")

        app.buttons["logOutButton"].tap()
        XCTAssertTrue(app.buttons["sendCodeButton"].waitForExistence(timeout: 15))
        shot(app, "signed-out")

        app.terminate()
        app = launch(locale: "en", keepSession: true)
        XCTAssertTrue(app.buttons["sendCodeButton"].waitForExistence(timeout: 15), "signed in again after relaunch")
    }

    // AC10: Swedish is the default before anyone signs in.
    func testSignInScreenInSwedish() {
        let app = launch(locale: "sv")
        let send = app.buttons["sendCodeButton"]
        XCTAssertTrue(send.waitForExistence(timeout: 15))
        XCTAssertEqual(send.label, "Skicka kod")
        shot(app, "sign-in-sv")
    }
}

/// AC6. Spends the address's and the IP's request-code allowance, so it runs on its own, last.
final class E2ERateLimitTests: E2ETestCase {
    private static let tooManyRequests = "Too many code requests. Wait a few minutes, then try again."

    func testRateLimitedMessage() {
        let app = launch(locale: "en")
        requestCode(app, email: uniqueEmail("rate"))

        let error = app.staticTexts["errorMessage"]
        let notice = app.staticTexts["noticeMessage"]
        // Five codes per address per 15 minutes (and five per IP per minute): the sixth request is
        // refused at the latest. Bounded, never a loop until success.
        for _ in 1...6 {
            app.buttons["resendButton"].tap()
            let settled = NSPredicate { _, _ in error.exists || notice.exists }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: settled, object: nil)], timeout: 15), .completed)
            if error.exists { break }
        }
        XCTAssertTrue(error.exists, "no 429 after six resends")
        XCTAssertEqual(error.label, Self.tooManyRequests)
        shot(app, "rate-limited")
    }
}

/// Seeds an account straight through the API, as the PWA would: request-code, verify, profile,
/// household, baby.
private struct API {
    let baseURL: String
    private let session = URLSession(configuration: .ephemeral)

    init(baseURL: String) {
        self.baseURL = baseURL
    }

    /// Returns the household's invite code.
    @MainActor
    func seedHousehold(email: String, name: String, baby: String, test: E2ETestCase) async throws -> String {
        let before = test.codeCount(for: email)
        _ = try await call("POST", "/auth/request-code", ["email": email])
        let code = try test.code(for: email, after: before)
        _ = try await call("POST", "/auth/verify", ["email": email, "code": code])
        let token = try await call("GET", "/auth/antiforgery")["token"] as? String ?? ""
        _ = try await call("PATCH", "/auth/me", ["name": name, "language": "en"], csrf: token)
        _ = try await call("POST", "/households", [:], csrf: token)
        _ = try await call("POST", "/babies", ["name": baby, "birthDate": "2026-10-01", "dueDate": NSNull(), "avatarColor": "sage"], csrf: token)
        return try await call("GET", "/households/current")["inviteCode"] as? String ?? ""
    }

    private func call(_ method: String, _ path: String, _ body: [String: Any]? = nil, csrf: String? = nil) async throws -> [String: Any] {
        var request = URLRequest(url: URL(string: baseURL + "/api/v1" + path)!)
        request.httpMethod = method
        if let body {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        request.setValue(csrf, forHTTPHeaderField: "X-CSRF-TOKEN")
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw URLError(.badServerResponse, userInfo: [NSLocalizedDescriptionKey: "\(method) \(path) → \(status)"])
        }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }
}

private extension String {
    func leftPadded(to length: Int) -> String {
        String(repeating: "0", count: max(0, length - count)) + self
    }
}
