import XCTest

/// The running drawer in each language with minutes on both sides: Left started 13 min ago, switched to Right 4 min
/// ago via `-babytabs-now`, then relaunched (`.keepStore`) without it since `AppClock` reads its offset once per launch.
@MainActor
final class BreastfeedDrawerScreenshots: LocalUITestCase {
    func testBreastfeedDrawerScreenshots() {
        // On the real clock the night schedule would dim these at night.
        let dayColors = ["-babytabs-night-mode", "NO"]
        func ago(_ minutes: Double) -> [String] {
            dayColors + [
                "-babytabs-now", ISO8601DateFormatter().string(from: Date().addingTimeInterval(-minutes * 60)),
            ]
        }
        for locale in ["en", "sv"] {
            let started = launch(locale: locale, mode: .seedEmptyBaby, extraArguments: ago(13))
            waitForHome(started)
            started.buttons["quickAction-feed"].tap()
            XCTAssertTrue(started.buttons["startLeftButton"].waitForExistence(timeout: 10))
            started.buttons["startLeftButton"].tap()
            XCTAssertTrue(started.buttons["switchSideButton"].waitForExistence(timeout: 10))
            started.terminate()

            let switched = launch(locale: locale, mode: .keepStore, extraArguments: ago(4))
            waitForHome(switched)
            switched.buttons["runningBreastfeedRow"].tap()
            XCTAssertTrue(switched.buttons["switchSideButton"].waitForExistence(timeout: 10))
            switched.buttons["switchSideButton"].tap()
            XCTAssertTrue(switched.descendants(matching: .any)["sideTile-right"].waitForExistence(timeout: 10))
            switched.terminate()

            let app = launch(
                locale: locale, mode: .keepStore, extraArguments: dayColors + ["-babytabs-saved-delay", "30"])
            waitForHome(app)
            app.buttons["runningBreastfeedRow"].tap()
            XCTAssertTrue(app.buttons["pauseButton"].waitForExistence(timeout: 10))
            shot(app, "breastfeed-running-\(locale)")
            app.buttons["pauseButton"].tap()
            XCTAssertTrue(app.buttons["resumeButton"].waitForExistence(timeout: 10))
            shot(app, "breastfeed-paused-\(locale)")
            app.buttons["finishButton"].tap()
            XCTAssertTrue(app.staticTexts["savedTitle"].waitForExistence(timeout: 10))
            shot(app, "breastfeed-saved-\(locale)")
            app.terminate()
        }
    }
}
