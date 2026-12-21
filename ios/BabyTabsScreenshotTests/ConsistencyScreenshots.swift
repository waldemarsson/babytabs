import XCTest

/// SWF-116 evidence: one card radius and one side margin on Today, Trends, onboarding, Account and a
/// log sheet, and the Trends title in English and Swedish.
@MainActor
final class ConsistencyScreenshots: LocalUITestCase {
    private let sampleNow = ["-babytabs-now", "2026-12-09T14:30:00+01:00"]

    func testTodayTrendsAndSheets() {
        for locale in ["en", "sv"] {
            let app = launch(locale: locale, mode: .seedSample, extraArguments: sampleNow)
            waitForHome(app)
            if locale == "en" {
                shot(app, "today-en")
                app.buttons["quickAction-bottle"].tap()
                XCTAssertTrue(app.descendants(matching: .any)["logSheet"].waitForExistence(timeout: 10), "no log sheet")
                shot(app, "log-sheet-en")
                dismissSheet(app)
                openSettings(app)
                shot(app, "account-en")
                goBack(app)
            }
            app.buttons["trendsButton"].tap()
            let tabs = app.segmentedControls["chartsTabs"]
            XCTAssertTrue(tabs.waitForExistence(timeout: 10), "no Trends tabs")
            shot(app, "trends-weight-\(locale)")
            tabs.buttons.element(boundBy: 1).tap()
            shot(app, "trends-sleep-\(locale)")
            app.terminate()
        }
    }

    func testOnboardingName() {
        let app = launch(locale: "en", mode: .reset)
        XCTAssertTrue(app.textFields["nameField"].waitForExistence(timeout: 15), "no name screen")
        shot(app, "onboarding-name-en")
    }
}
