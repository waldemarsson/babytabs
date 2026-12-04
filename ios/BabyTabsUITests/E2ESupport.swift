import XCTest

/// Base for the XCUITests that run against the local backend. `ios/scripts/e2e-test.sh` sets
/// `BABYTABS_E2E_API_URL` and `BABYTABS_E2E_LOG` (a file following `docker compose logs backend`);
/// without them every test skips, so CI and a plain `xcodebuild test` stay green.
@MainActor
class E2ETestCase: XCTestCase {
    var apiURL: String { ProcessInfo.processInfo.environment["BABYTABS_E2E_API_URL"] ?? "" }
    private var logPath: String { ProcessInfo.processInfo.environment["BABYTABS_E2E_LOG"] ?? "" }

    override func setUpWithError() throws {
        continueAfterFailure = false
        let environment = ProcessInfo.processInfo.environment
        guard environment["BABYTABS_E2E_API_URL"] != nil, environment["BABYTABS_E2E_LOG"] != nil else {
            throw XCTSkip("Needs the local backend: run ios/scripts/e2e-test.sh")
        }
    }

    /// A fresh launch against the local backend, signed out unless `keepSession`.
    func launch(locale: String = "en", keepSession: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["BABYTABS_API_URL"] = apiURL
        app.launchArguments += ["-babytabs-locale", locale]
        if !keepSession {
            app.launchArguments.append("-babytabs-reset-session")
        }
        app.launch()
        return app
    }

    /// Each test its own address: request-code is limited per address as well as per IP.
    func uniqueEmail(_ test: String) -> String {
        "ios-e2e-\(test)-\(Int(Date().timeIntervalSince1970 * 1000))@example.com"
    }

    // MARK: Login codes from the backend log

    /// Codes already logged for `email`; pass it to `code(for:after:)` to get only a newer one.
    func codeCount(for email: String) -> Int {
        codes(for: email).count
    }

    /// The newest code sent to `email` once more than `count` have been logged; polls ≤ 15 s.
    func code(for email: String, after count: Int) throws -> String {
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline {
            let codes = codes(for: email)
            if codes.count > count, let newest = codes.last { return newest }
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        throw NoCode(email: email)
    }

    struct NoCode: Error, CustomStringConvertible {
        let email: String
        var description: String { "No new login code for \(email) in the backend log within 15 s" }
    }

    private func codes(for email: String) -> [String] {
        // `LoggingEmailSender`: "… To: <address>; Subject: Your BabyTabs sign-in code\n<code> is your …",
        // one console line per email.
        guard let log = try? String(contentsOfFile: logPath, encoding: .utf8),
              let pattern = try? NSRegularExpression(pattern: "To: \(NSRegularExpression.escapedPattern(for: email)); Subject: \\D*(\\d{6})")
        else { return [] }
        return pattern.matches(in: log, range: NSRange(log.startIndex..., in: log)).compactMap {
            Range($0.range(at: 1), in: log).map { String(log[$0]) }
        }
    }

    // MARK: UI steps

    func shot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func type(_ text: String, into element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 10), "\(element) missing")
        element.tap()
        element.typeText(text)
    }

    /// Email step → code screen; returns how many codes the address had before this request.
    @discardableResult
    func requestCode(_ app: XCUIApplication, email: String) -> Int {
        let before = codeCount(for: email)
        type(email, into: app.textFields["emailField"])
        app.buttons["sendCodeButton"].tap()
        XCTAssertTrue(app.textFields["codeField"].waitForExistence(timeout: 15), "no code screen")
        return before
    }

    func enterCode(_ app: XCUIApplication, _ code: String) {
        let field = app.textFields["codeField"]
        field.tap()
        if let current = field.value as? String, current.count == 6, current.allSatisfy(\.isNumber) {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 6))
        }
        field.typeText(code)
        app.buttons["signInButton"].tap()
    }

    /// Sign in through the UI to a new account; ends on the name step.
    func signIn(_ app: XCUIApplication, email: String) throws {
        let before = requestCode(app, email: email)
        enterCode(app, try code(for: email, after: before))
        XCTAssertTrue(app.textFields["nameField"].waitForExistence(timeout: 15), "no name step")
    }

    func enterName(_ app: XCUIApplication, _ name: String) {
        type(name, into: app.textFields["nameField"])
        app.buttons["continueButton"].tap()
        XCTAssertTrue(app.buttons["createHouseholdButton"].waitForExistence(timeout: 15), "no household step")
    }

    func addBaby(_ app: XCUIApplication, _ name: String, color: String = "peach", screenshot: String? = nil) {
        // The trailing newline submits the field, which dismisses the keyboard.
        type(name + "\n", into: app.textFields["babyNameField"])
        app.buttons["swatch-\(color)"].tap()
        if let screenshot { shot(app, screenshot) }
        app.buttons["addBabyButton"].tap()
    }

    func waitForHome(_ app: XCUIApplication, baby: String) {
        let babyName = app.staticTexts["homeBabyName"]
        XCTAssertTrue(babyName.waitForExistence(timeout: 15), "no home screen")
        XCTAssertEqual(babyName.label, baby)
    }
}
