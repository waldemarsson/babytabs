import XCTest

/// Today in Swedish, at default and the largest non-accessibility text size (SWF-57 AC8), and its states
/// in both languages (SWF-174).
@MainActor
final class TodayScreenshots: LocalUITestCase {
    func testSwedishAndLargeText() {
        let sampleNow = ["-babytabs-now", "2026-12-09T14:30:00+01:00"]
        let sv = launch(locale: "sv", mode: .seedSample, extraArguments: sampleNow)
        waitForHome(sv)
        let feed = sv.descendants(matching: .any)["status-feed"]
        XCTAssertTrue(feed.waitForExistence(timeout: 10))
        XCTAssertTrue(feed.label.contains("matningar"), feed.label)
        shot(sv, "ac8-sv")
        sv.terminate()

        let large = launch(
            locale: "sv", mode: .seedSample,
            extraArguments: sampleNow + [
                "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL",
            ])
        waitForHome(large)
        XCTAssertTrue(large.descendants(matching: .any)["status-feed"].waitForExistence(timeout: 10))
        shot(large, "ac8-sv-xxxlarge")
    }

    private func launch(_ scenario: String, at time: String, locale: String, extra: [String] = []) -> XCUIApplication {
        let app = launch(
            locale: locale, mode: .keepStore,
            extraArguments: clock("2026-11-20T\(time)") + ["-babytabs-seed-sleep-history", scenario] + extra)
        waitForHome(app)
        XCTAssertTrue(app.descendants(matching: .any)["sleepCard"].waitForExistence(timeout: 10), "no Sleep card")
        return app
    }

    private func clock(_ time: String, nightMode: Bool = false) -> [String] {
        ["-babytabs-now", "\(time):00+01:00", "-babytabs-night-mode", nightMode ? "YES" : "NO"]
    }

    /// SWF-174: the Sleep card in each daytime state.
    func testSleepCardStates() {
        for locale in ["sv", "en"] {
            for (name, scenario, time) in [
                ("before", "awake", "12:00"), ("window", "awake", "12:50"), ("after", "awake", "13:25"),
                ("bedtime", "evening", "18:00"), ("asleep", "asleep", "09:40"),
            ] {
                let app = launch(scenario, at: time, locale: locale)
                shot(app, "swf174-\(name)-\(locale)")
                app.terminate()
            }
            let off = launch("awake", at: "12:00", locale: locale, extra: ["-babytabs-nap-prediction", "<false/>"])
            XCTAssertFalse(off.descendants(matching: .any)["sleepTrack"].exists, "a track without a prediction")
            shot(off, "swf174-no-prediction-\(locale)")
            off.terminate()
        }
    }

    /// SWF-174: the first day, feeding now, and a past day.
    func testFirstDayFeedingAndPastDay() {
        for locale in ["sv", "en"] {
            let first = launch(locale: locale, mode: .seedEmptyBaby, extraArguments: clock("2026-12-09T10:00"))
            waitForHome(first)
            XCTAssertTrue(first.buttons["logPastSleepLink"].waitForExistence(timeout: 10), "no way to log a sleep")
            shot(first, "swf174-first-day-\(locale)")
            first.buttons["logPastSleepLink"].tap()
            XCTAssertTrue(first.buttons["savePastSleepButton"].waitForExistence(timeout: 10), "link opened nothing")
            first.terminate()

            let sample = launch(locale: locale, mode: .seedSample, extraArguments: clock("2026-12-09T14:30"))
            waitForHome(sample)
            XCTAssertTrue(sample.descendants(matching: .any)["timeline"].waitForExistence(timeout: 10))
            shot(sample, "swf174-day-\(locale)")
            sample.buttons["previousDayButton"].tap()
            expectation(
                for: NSPredicate(format: "exists == false"),
                evaluatedWith: sample.descendants(matching: .any)["sleepCard"])
            waitForExpectations(timeout: 10)
            XCTAssertTrue(sample.descendants(matching: .any)["timeline"].waitForExistence(timeout: 10))
            shot(sample, "swf174-past-day-\(locale)")
            sample.buttons["quickAction-breastfeed"].tap()
            let start = sample.buttons["startRightButton"]
            XCTAssertTrue(start.waitForExistence(timeout: 10), "no breastfeed sheet")
            start.tap()
            XCTAssertTrue(sample.buttons["finishButton"].waitForExistence(timeout: 10), "breastfeed didn't start")
            sample.terminate()
            let feeding = launch(locale: locale, mode: .keepStore, extraArguments: clock("2026-12-09T14:42"))
            waitForHome(feeding)
            XCTAssertTrue(feeding.buttons["runningBreastfeedRow"].waitForExistence(timeout: 10), "nothing running")
            shot(feeding, "swf174-feeding-\(locale)")
            feeding.terminate()
        }
    }

    /// SWF-174: a night with a waking, logged step by step, seen at 03:00 in night mode.
    func testNightAt0300() {
        for locale in ["sv", "en"] {
            func step(_ time: String, seed: [String] = [], nightMode: Bool = false, _ act: (XCUIApplication) -> Void) {
                let app = launch(
                    locale: locale, mode: .keepStore, extraArguments: clock(time, nightMode: nightMode) + seed)
                waitForHome(app)
                act(app)
                app.terminate()
            }
            func value(_ button: String, _ condition: String, _ app: XCUIApplication) {
                expectation(for: NSPredicate(format: condition), evaluatedWith: app.buttons[button])
                waitForExpectations(timeout: 10)
            }
            step("2026-11-19T18:10", seed: ["-babytabs-seed-sleep-history", "evening"]) { app in
                app.buttons["quickAction-vitaminD"].tap()
                value("quickAction-vitaminD", "isEnabled == false", app)
            }
            step("2026-11-19T19:30") { app in
                app.buttons["quickAction-sleep"].tap()
                XCTAssertTrue(app.buttons["runningSleepRow"].waitForExistence(timeout: 10), "no night sleep")
            }
            step("2026-11-20T00:30") { app in
                app.buttons["quickAction-sleep"].tap()
                app.buttons["stopSleepButton"].tap()
                value("quickAction-sleep", "value == ''", app)
                app.buttons["quickAction-diaper"].tap()
                app.buttons["diaper-pee-small"].tap()
                app.buttons["quickAction-bottle"].tap()
                app.buttons["preset-120"].tap()
                app.buttons["saveButton"].tap()
                expectation(
                    for: NSPredicate(format: "count == 3"),
                    evaluatedWith: app.buttons.matching(identifier: "timelineRow"))
                waitForExpectations(timeout: 10)
            }
            step("2026-11-20T00:50") { app in
                app.buttons["quickAction-sleep"].tap()
                XCTAssertTrue(app.buttons["runningSleepRow"].waitForExistence(timeout: 10), "no second sleep")
            }
            step("2026-11-20T03:00", nightMode: true) { app in
                XCTAssertTrue(app.buttons["runningSleepRow"].waitForExistence(timeout: 10), "not asleep")
                shot(app, "swf174-night-0300-\(locale)")
            }
        }
    }
}
