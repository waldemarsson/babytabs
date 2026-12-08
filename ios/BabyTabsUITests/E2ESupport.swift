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
    func launch(locale: String = "en", keepSession: Bool = false, arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["BABYTABS_API_URL"] = apiURL
        app.launchArguments += ["-babytabs-locale", locale] + arguments
        // Long enough to read and screenshot a Saved confirmation before it returns to Today.
        app.launchArguments += ["-babytabs-saved-delay", "4"]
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

    /// Today's avatar → Settings home.
    func openSettings(_ app: XCUIApplication) {
        app.buttons["accountButton"].tap()
        XCTAssertTrue(app.buttons["settingsAccountRow"].waitForExistence(timeout: 10), "no settings screen")
    }

    /// Settings home → Account, which holds the name, language and Log out.
    func openAccount(_ app: XCUIApplication) {
        openSettings(app)
        app.buttons["settingsAccountRow"].tap()
        XCTAssertTrue(app.buttons["logOutButton"].waitForExistence(timeout: 10), "no account screen")
    }

    /// Closes a log sheet or drawer by tapping Today above it.
    func dismissSheet(_ app: XCUIApplication) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
    }

    /// The navigation bar's back button.
    func goBack(_ app: XCUIApplication) {
        app.navigationBars.buttons.firstMatch.tap()
    }

    /// Scrolls until `element` is on screen: a list only holds the rows near the visible ones, so a
    /// row further down doesn't exist until it is scrolled to. Down first, then back up.
    func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        var up = 0, down = 0
        while !(element.exists && element.isHittable), up + down < 30 {
            if up >= 15 || (element.exists && element.frame.maxY < app.frame.height * 0.3) {
                app.swipeDown()
                down += 1
            } else {
                app.swipeUp()
                up += 1
            }
        }
    }

    /// Drags Today down from its upper part.
    func pullToRefresh(_ app: XCUIApplication) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
    }

    /// The account signed up through `api` signs in through the app and lands on Today.
    func signInToToday(_ app: XCUIApplication, email: String, baby: String) throws {
        let before = requestCode(app, email: email)
        enterCode(app, try code(for: email, after: before))
        waitForHome(app, baby: baby)
    }

    /// Today for `baby`: its name is a plain text with one baby, the picker button with two or more.
    func waitForHome(_ app: XCUIApplication, baby: String) {
        let babyName = app.descendants(matching: .any).matching(NSPredicate(format: "identifier IN %@", ["homeBabyName", "babyPicker"])).firstMatch
        XCTAssertTrue(babyName.waitForExistence(timeout: 15), "no home screen")
        XCTAssertEqual(babyName.label, baby)
    }
}

/// Seeds an account straight through the API, as the PWA would: request-code, verify, profile,
/// household, baby.
struct API {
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

    /// Signs a new account in and names it; the session's cookies stay with this `API`.
    @MainActor
    func signUp(email: String, name: String, test: E2ETestCase) async throws {
        let before = test.codeCount(for: email)
        _ = try await call("POST", "/auth/request-code", ["email": email])
        let code = try test.code(for: email, after: before)
        _ = try await call("POST", "/auth/verify", ["email": email, "code": code])
        _ = try await call("PATCH", "/auth/me", ["name": name, "language": "en"], csrf: try await csrf())
    }

    /// The account's language, which the app adopts at launch over `-babytabs-locale`.
    func setLanguage(_ language: String, name: String) async throws {
        _ = try await call("PATCH", "/auth/me", ["name": name, "language": language], csrf: try await csrf())
    }

    func joinHousehold(code: String) async throws {
        _ = try await call("POST", "/households/join", ["code": code], csrf: try await csrf())
    }

    func createHousehold() async throws {
        _ = try await call("POST", "/households", [:], csrf: try await csrf())
    }

    func inviteCode() async throws -> String {
        try await call("GET", "/households/current")["inviteCode"] as? String ?? ""
    }

    /// Returns the new baby's id.
    func addBaby(_ name: String, birthDate: String = "2026-10-01") async throws -> String {
        _ = try await call("POST", "/babies", ["name": name, "birthDate": birthDate, "dueDate": NSNull(), "avatarColor": "sage"], csrf: try await csrf())
        let babies = try await call("GET", "/households/current")["babies"] as? [[String: Any]] ?? []
        return babies.last?["id"] as? String ?? ""
    }

    func logBottle(babyId: String, amountMl: Int) async throws {
        _ = try await call("POST", "/babies/\(babyId)/feeds/bottle", ["amountMl": amountMl], csrf: try await csrf())
    }

    /// Starts a sleep as the PWA does; returns its event id.
    func startSleep(babyId: String) async throws -> String {
        try await call("POST", "/babies/\(babyId)/sleep/start", [:], csrf: try await csrf())["id"] as? String ?? ""
    }

    func stopSleep(eventId: String) async throws {
        _ = try await call("POST", "/events/\(eventId)/sleep/stop", [:], csrf: try await csrf())
    }

    /// Returns the diaper's event id.
    func logDiaper(babyId: String, pee: Bool, poop: Bool, size: String?) async throws -> String {
        var body: [String: Any] = ["pee": pee, "poop": poop]
        body["size"] = size
        return try await call("POST", "/babies/\(babyId)/diapers", body, csrf: try await csrf())["id"] as? String ?? ""
    }

    func logVitaminD(babyId: String) async throws {
        _ = try await call("POST", "/babies/\(babyId)/vitamin-d", [:], csrf: try await csrf())
    }

    /// `PATCH /events/{id}` with `body` as given.
    func editEvent(_ eventId: String, _ body: [String: Any]) async throws {
        _ = try await call("PATCH", "/events/\(eventId)", body, csrf: try await csrf())
    }

    func updateBaby(_ babyId: String, name: String, birthDate: String) async throws {
        _ = try await call("PATCH", "/babies/\(babyId)", ["name": name, "birthDate": birthDate, "dueDate": NSNull(), "avatarColor": "sage"], csrf: try await csrf())
    }

    func deleteEvent(_ eventId: String) async throws {
        _ = try await call("DELETE", "/events/\(eventId)", csrf: try await csrf())
    }

    /// Starts a breastfeed as the PWA does; returns its event id.
    func startBreastfeed(babyId: String, side: String) async throws -> String {
        try await call("POST", "/babies/\(babyId)/feeds/breast/start", ["side": side], csrf: try await csrf())["eventId"] as? String ?? ""
    }

    /// `switch`, `pause` or `resume`.
    func breastfeed(_ action: String, eventId: String) async throws {
        _ = try await call("POST", "/events/\(eventId)/feeds/breast/\(action)", [:], csrf: try await csrf())
    }

    func finishBreastfeed(eventId: String) async throws {
        _ = try await call("POST", "/events/\(eventId)/feeds/breast/finish", [:], csrf: try await csrf())
    }

    func breastRecommendation(babyId: String) async throws -> String? {
        try await call("GET", "/babies/\(babyId)/feeds/breast/recommendation")["side"] as? String
    }

    /// The Stockholm day's events, newest first.
    func events(babyId: String, date: String) async throws -> [[String: Any]] {
        let data = try await send("GET", "/babies/\(babyId)/events?date=\(date)")
        return (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] ?? []
    }

    func today(babyId: String) async throws -> [String: Any] {
        try await call("GET", "/babies/\(babyId)/today")
    }

    /// Everything tracked, the vitamin D warning on from `vitaminDWarningHour`.
    func setPreferences(vitaminDWarningHour: Int) async throws {
        let preferences: [String: Any] = [
            "trackSleep": true, "trackFeed": true, "trackDiaper": true, "trackVitaminD": true, "trackDevelopment": false,
            "vitaminDWarningEnabled": true, "vitaminDWarningHour": vitaminDWarningHour,
        ]
        _ = try await call("PUT", "/households/current/preferences", preferences, csrf: try await csrf())
    }

    /// Everything tracked except, when `trackDevelopment` is false, the development surface.
    func setDevelopmentTracking(_ trackDevelopment: Bool) async throws {
        let preferences: [String: Any] = [
            "trackSleep": true, "trackFeed": true, "trackDiaper": true, "trackVitaminD": true, "trackDevelopment": trackDevelopment,
            "vitaminDWarningEnabled": true, "vitaminDWarningHour": 12,
        ]
        _ = try await call("PUT", "/households/current/preferences", preferences, csrf: try await csrf())
    }

    /// The Stockholm date `daysAgo` days back, `YYYY-MM-DD`.
    static func stockholmDate(daysAgo: Int) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        let day = calendar.date(byAdding: .day, value: -daysAgo, to: Date())!
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    private func csrf() async throws -> String {
        try await call("GET", "/auth/antiforgery")["token"] as? String ?? ""
    }

    private func call(_ method: String, _ path: String, _ body: [String: Any]? = nil, csrf: String? = nil) async throws -> [String: Any] {
        let data = try await send(method, path, body, csrf: csrf)
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    private func send(_ method: String, _ path: String, _ body: [String: Any]? = nil, csrf: String? = nil) async throws -> Data {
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
        return data
    }
}
