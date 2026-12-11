import XCTest

/// Captures the current app on the mockups' three screens from seeded accounts. Not part of any
/// target: `capture-baseline.sh` copies it into `BabyTabsUITests` for one run and removes it.
final class BaselineCaptureTests: E2ETestCase {
    func testBaseline() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let todayEmail = environment["BASELINE_TODAY_EMAIL"], let babyId = environment["BASELINE_TODAY_BABY_ID"],
            let chartsEmail = environment["BASELINE_CHARTS_EMAIL"]
        else {
            throw XCTSkip("Run ios/Mockups/scripts/capture-baseline.sh")
        }

        // Today: seed-today.sh's account, awake with a full day logged.
        var app = launch()
        try signInToToday(app, email: todayEmail, baby: "Elsa")
        XCTAssertTrue(app.descendants(matching: .any)["timeline"].waitForExistence(timeout: 10))
        shot(app, "baseline-today")

        // Breastfeed: a session started on the right and switched to the left.
        let api = API(baseURL: apiURL)
        try await api.signUp(email: todayEmail, name: "Ann", test: self)
        let feed = try await api.startBreastfeed(babyId: babyId, side: "right")
        try await Task.sleep(for: .seconds(3))
        try await api.breastfeed("switch", eventId: feed)
        pullToRefresh(app)
        let hero = app.descendants(matching: .any)["feedHero"]
        XCTAssertTrue(hero.waitForExistence(timeout: 10), "no feed hero")
        hero.tap()
        XCTAssertTrue(app.buttons["finishButton"].waitForExistence(timeout: 10), "no running breastfeed")
        try await Task.sleep(for: .seconds(5))
        shot(app, "baseline-breastfeed")
        app.terminate()

        // Charts: seed-charts.sh's account, Sleep over 7 days.
        app = launch()
        try signInToToday(app, email: chartsEmail, baby: "Elsa")
        app.buttons["roundLink-charts"].tap()
        XCTAssertTrue(app.buttons["chartsTab-sleep"].waitForExistence(timeout: 10))
        app.buttons["chartsTab-sleep"].tap()
        app.buttons["range-7"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["historyChart"].waitForExistence(timeout: 10))
        try await Task.sleep(for: .seconds(1))
        shot(app, "baseline-charts")
    }
}
