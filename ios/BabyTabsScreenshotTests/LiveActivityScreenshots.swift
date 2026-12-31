import XCTest

/// SWF-73: the real sleep Live Activity on the simulator's Lock Screen (the cover sheet), in the
/// Dynamic Island compact and expanded, in English and Swedish. It has no Stop sleep button (SWF-221):
/// a tap opens the running sleep in the app, which stops it. SpringBoard draws the timers against the
/// real clock, not `-babytabs-now`, so the sleep is seeded 18 minutes before the real now
/// (`asleepRecent`).
@MainActor
final class LiveActivityScreenshots: LocalUITestCase {
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    private func launchAsleep(
        locale: String = "en", seed: String = "asleepRecent", extra: [String] = []
    ) -> XCUIApplication {
        let app = launch(
            locale: locale, mode: .keepStore, liveActivity: true,
            extraArguments: ["-babytabs-seed-sleep-history", seed] + extra)
        waitForHome(app)
        return app
    }

    private func element(_ label: String) -> XCUIElement {
        springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", label)).firstMatch
    }

    /// Pulls the cover sheet (the Lock Screen with its Live Activities) down from the top left, and
    /// answers iOS's one-time "Allow Live Activities from BabyTabs?" under the first activity.
    private func showLockScreen() {
        let start = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.005))
        start.press(
            forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.7)))
        let allow = springboard.buttons.matching(NSPredicate(format: "label IN %@", ["Allow", "Always Allow"]))
            .firstMatch
        if allow.waitForExistence(timeout: 3) { allow.tap() }
    }

    /// Only what is on screen counts: a Home Screen widget under the cover sheet keeps its own Stop sleep.
    private func assertNoStopButton(_ message: String, label: String = "Stop sleep") {
        let stops = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", label))
        XCTAssertFalse(stops.allElementsBoundByIndex.contains { $0.exists && $0.isHittable }, message)
    }

    /// The card's bottom edge, under its last line, where Stop sleep was.
    private func tapCardBottom(under line: XCUIElement) {
        line.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1)).withOffset(CGVector(dx: 0, dy: 6)).tap()
    }

    private func hideLockScreen() {
        XCUIDevice.shared.press(.home)
    }

    func testLiveActivity() {
        // Swedish: the app's language, whatever the device's.
        let sv = launchAsleep(locale: "sv")
        XCUIDevice.shared.press(.home)
        showLockScreen()
        XCTAssertTrue(element("Freja sover").waitForExistence(timeout: 15), "sv: no Live Activity on the Lock Screen")
        assertNoStopButton("sv: a Stop sleep button on the card", label: "Stoppa sömn")
        shot(springboard, "ac3-lockscreen-sv")
        hideLockScreen()
        sv.terminate()

        let app = launchAsleep(locale: "en")
        XCUIDevice.shared.press(.home)
        // Compact: the app is in the background, so the island shows the moon and the timer.
        XCTAssertTrue(springboard.wait(for: .runningForeground, timeout: 10))
        sleep(2)
        shot(springboard, "ac3-island-compact-en")

        // Expanded: a long press on the island.
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.025)).press(forDuration: 1.2)
        XCTAssertTrue(element("Freja · ").waitForExistence(timeout: 10), "en: island didn't expand")
        assertNoStopButton("a Stop sleep button in the island")
        shot(springboard, "ac3-island-expanded-en")
        XCUIDevice.shared.press(.home)

        showLockScreen()
        XCTAssertTrue(element("Freja is sleeping").waitForExistence(timeout: 15), "en: no Live Activity")
        XCTAssertTrue(element("Wake ").exists, "en: no wake line")
        shot(springboard, "ac3-lockscreen-en")

        assertNoStopButton("en: a Stop sleep button on the card")

        // A tap where the button was leaves the sleep running and opens it; the drawer stops it.
        tapCardBottom(under: element("Wake "))
        let drawer = app.descendants(matching: .any)["runningDrawer"]
        XCTAssertTrue(drawer.waitForExistence(timeout: 15), "the card's tap opened no drawer")
        XCTAssertTrue(drawer.staticTexts["Freja is asleep"].waitForExistence(timeout: 5), "the tap stopped the sleep")
        shot(app, "swf221-drawer-after-card-tap")
        drawer.buttons["stopSleepButton"].firstMatch.tap()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: drawer)
        waitForExpectations(timeout: 10)
        XCUIDevice.shared.press(.home)
        showLockScreen()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: element("Freja is sleeping"))
        waitForExpectations(timeout: 15)
        shot(springboard, "ac4-lockscreen-after-stop")
        hideLockScreen()

        app.activate()
        let header = app.descendants(matching: .any)["sleepCardHeader"]
        XCTAssertTrue(header.waitForExistence(timeout: 10), "no Sleep card")
        expectation(for: NSPredicate(format: "label CONTAINS %@", "Awake"), evaluatedWith: header)
        waitForExpectations(timeout: 10)
        shot(app, "ac4-today-after-stop")
    }

    /// SWF-188 AC6: without a prediction there is no wake line, and no gap where it was.
    func testWithoutAPrediction() {
        let app = launchAsleep(extra: ["-babytabs-nap-prediction", "<false/>"])
        XCUIDevice.shared.press(.home)
        showLockScreen()
        XCTAssertTrue(element("Freja is sleeping").waitForExistence(timeout: 15), "no Live Activity")
        XCTAssertFalse(element("Wake ").exists, "a wake line without a prediction")
        assertNoStopButton("a Stop sleep button without a prediction")
        shot(springboard, "swf188-lockscreen-no-prediction-en")
        hideLockScreen()
        app.terminate()
    }

    /// SWF-169 AC6: a tap on the card lands on that baby's running sleep, over another sheet, for
    /// a baby Today doesn't show, and on a cold launch.
    func testATapOnTheCardOpensTheRunningSleep() {
        let app = launchAsleep(seed: "bothAsleepRecent")
        let drawer = app.descendants(matching: .any)["runningDrawer"]
        app.buttons["quickAction-feed"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["logSheet"].waitForExistence(timeout: 10), "no feed sheet")

        XCUIDevice.shared.press(.home)
        showLockScreen()
        XCTAssertTrue(element("Rowan is sleeping").waitForExistence(timeout: 15), "no card for Rowan")
        shot(springboard, "swf169-two-cards")
        // The first tap on a stack of cards only fans it out.
        element("Rowan is sleeping").tap()
        sleep(1)
        element("Rowan is sleeping").tap()
        XCTAssertTrue(drawer.waitForExistence(timeout: 15), "the card's tap opened no drawer")
        XCTAssertTrue(drawer.staticTexts["Rowan is asleep"].waitForExistence(timeout: 5), "wrong baby's drawer")
        XCTAssertFalse(app.descendants(matching: .any)["logSheet"].exists, "the feed sheet is still open")
        waitForHome(app, baby: "Rowan")
        shot(app, "swf169-card-tap-drawer")

        XCUIDevice.shared.press(.home)
        app.terminate()
        showLockScreen()
        XCTAssertTrue(element("Freja is sleeping").waitForExistence(timeout: 15), "no card for Freja")
        element("Freja is sleeping").tap()
        if !app.wait(for: .runningForeground, timeout: 3) { element("Freja is sleeping").tap() }
        XCTAssertTrue(drawer.waitForExistence(timeout: 20), "cold launch: no drawer")
        XCTAssertTrue(drawer.staticTexts["Freja is asleep"].waitForExistence(timeout: 5), "cold launch: wrong baby")
        shot(app, "swf169-card-tap-cold-launch")
        drawer.buttons["stopSleepButton"].firstMatch.tap()

        // Freja's card goes; Rowan's stays.
        XCUIDevice.shared.press(.home)
        showLockScreen()
        XCTAssertTrue(element("Rowan is sleeping").waitForExistence(timeout: 15), "Rowan's card went too")
        XCTAssertFalse(element("Freja is sleeping").exists, "Freja's card is still there")
        shot(springboard, "swf169-one-card-left")
    }
}
