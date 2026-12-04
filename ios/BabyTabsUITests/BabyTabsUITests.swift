//
//  BabyTabsUITests.swift
//  BabyTabsUITests
//

import XCTest

/// The placeholder screen's flows. They run without a backend (CI has none): the unreachable path is
/// forced with `BABYTABS_API_URL=http://localhost:1`.
@MainActor
final class BabyTabsUITests: XCTestCase {
    private static let unreachableURL = "http://localhost:1"

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// `-babytabs-locale <code>` lands in UserDefaults' argument domain, so it pins the language
    /// for that launch without touching the stored choice.
    private func launch(language: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["BABYTABS_API_URL"] = Self.unreachableURL
        if let language {
            app.launchArguments += ["-babytabs-locale", language]
        }
        app.launch()
        return app
    }

    private func screenshot(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    // AC10
    func testShowsTheConfiguredURLAndUnreachable() {
        let app = launch(language: "en")
        XCTAssertEqual(app.staticTexts["apiBaseURL"].label, Self.unreachableURL)
        let status = app.staticTexts["healthStatus"]
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        let unreachable = NSPredicate(format: "label == %@", "Can't reach BabyTabs")
        wait(for: [expectation(for: unreachable, evaluatedWith: status)], timeout: 20)
        screenshot(app, "ac10-unreachable")
    }

    // AC9
    func testLanguageSwitchesLiveAndSurvivesARelaunch() {
        var app = launch(language: "en")
        XCTAssertTrue(app.buttons["retryButton"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons["retryButton"].label, "Try again")
        screenshot(app, "ac9-en")

        app.segmentedControls["languagePicker"].buttons["Svenska"].tap()
        XCTAssertEqual(app.buttons["retryButton"].label, "Försök igen")
        screenshot(app, "ac9-sv")

        app.terminate()
        app = launch()
        XCTAssertTrue(app.buttons["retryButton"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons["retryButton"].label, "Försök igen")

        // Back to English, relaunched: English survives too, so it isn't just the Swedish default.
        app.segmentedControls["languagePicker"].buttons["English"].tap()
        XCTAssertEqual(app.buttons["retryButton"].label, "Try again")
        app.terminate()
        app = launch()
        XCTAssertTrue(app.buttons["retryButton"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons["retryButton"].label, "Try again")
    }
}
