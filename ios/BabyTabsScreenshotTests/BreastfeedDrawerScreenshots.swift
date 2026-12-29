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

    /// SWF-218: Today before and after Finish, when a bottle was logged halfway through a 20 min breastfeed.
    func testFinishAfterABottleDuringTheFeed() {
        let now = Date()
        func ago(_ minutes: Double) -> [String] {
            [
                "-babytabs-night-mode", "NO", "-babytabs-now",
                ISO8601DateFormatter().string(from: now.addingTimeInterval(-minutes * 60)),
            ]
        }
        let started = launch(mode: .seedEmptyBaby, extraArguments: ago(20))
        waitForHome(started)
        started.buttons["quickAction-feed"].tap()
        XCTAssertTrue(started.buttons["startLeftButton"].waitForExistence(timeout: 10))
        started.buttons["startLeftButton"].tap()
        XCTAssertTrue(started.buttons["switchSideButton"].waitForExistence(timeout: 10))
        started.terminate()

        let bottle = launch(mode: .keepStore, extraArguments: ago(10))
        waitForHome(bottle)
        bottle.buttons["runningBreastfeedRow"].tap()
        XCTAssertTrue(bottle.buttons["logBottleButton"].waitForExistence(timeout: 10))
        bottle.buttons["logBottleButton"].tap()
        XCTAssertTrue(bottle.buttons["preset-60"].waitForExistence(timeout: 10))
        bottle.buttons["preset-60"].tap()
        XCTAssertTrue(bottle.buttons["timelineRow"].waitForExistence(timeout: 10))
        bottle.terminate()

        let app = launch(mode: .keepStore, extraArguments: ago(0))
        waitForHome(app)
        let feed = app.descendants(matching: .any)["status-feed"]
        XCTAssertTrue(feed.waitForExistence(timeout: 10))
        XCTAssertTrue(feed.label.contains("Feeding now"), feed.label)
        shot(app, "swf218-before-finish")
        app.buttons["runningBreastfeedRow"].tap()
        XCTAssertTrue(app.buttons["finishButton"].waitForExistence(timeout: 10))
        app.buttons["finishButton"].tap()
        expectation(for: NSPredicate(format: "label CONTAINS %@", "Fed just now"), evaluatedWith: feed)
        expectation(
            for: NSPredicate(format: "hittable == true"), evaluatedWith: app.buttons["quickAction-feed"])
        waitForExpectations(timeout: 10)
        XCTAssertTrue(feed.label.contains("Breast, left 20 min"), feed.label)
        shot(app, "swf218-after-finish")
    }
}
