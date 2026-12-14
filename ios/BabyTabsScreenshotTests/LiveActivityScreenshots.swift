import XCTest

/// SWF-73: the real sleep Live Activity on the simulator's Lock Screen (the cover sheet), in the
/// Dynamic Island compact and expanded, in English and Swedish, and its Stop sleep button stopping
/// the sleep in the app. SpringBoard draws the timers against the real clock, not `-babytabs-now`,
/// so the sleep is seeded 18 minutes before the real now (`asleepRecent`).
@MainActor
final class LiveActivityScreenshots: LocalUITestCase {
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    private func launchAsleep(locale: String) -> XCUIApplication {
        let app = launch(
            locale: locale, mode: .keepStore, liveActivity: true,
            extraArguments: ["-babytabs-seed-sleep-history", "asleepRecent"])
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

    private func hideLockScreen() {
        XCUIDevice.shared.press(.home)
    }

    func testLiveActivity() {
        // Swedish: the app's language, whatever the device's.
        let sv = launchAsleep(locale: "sv")
        XCUIDevice.shared.press(.home)
        showLockScreen()
        XCTAssertTrue(element("Freja sover").waitForExistence(timeout: 15), "sv: no Live Activity on the Lock Screen")
        XCTAssertTrue(element("Stoppa sömn").exists, "sv: no Stop sleep button")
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
        shot(springboard, "ac3-island-expanded-en")
        XCUIDevice.shared.press(.home)

        showLockScreen()
        XCTAssertTrue(element("Freja is sleeping").waitForExistence(timeout: 15), "en: no Live Activity")
        shot(springboard, "ac3-lockscreen-en")

        // AC4: Stop sleep on the Lock Screen stops the sleep in the app and ends the activity.
        let stop = springboard.buttons.matching(NSPredicate(format: "label == %@", "Stop sleep")).firstMatch
        XCTAssertTrue(stop.waitForExistence(timeout: 5), "en: no Stop sleep button")
        stop.tap()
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
}
