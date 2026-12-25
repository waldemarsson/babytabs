import XCTest

/// SWF-156 evidence: the baby monitor's screens and Today's banner in English, Swedish, Ultra-Dim and XXXL.
/// The other iPhone is `DemoMonitorNetwork`, except in `testListensToAnotherSimulator`.
@MainActor
final class BabyMonitorScreenshots: LocalUITestCase {
    private func start(
        _ scenario: String = "quiet", locale: String = "en", nightMode: Bool = false, large: Bool = false,
        notifications: String = "granted", extra: [String] = []
    ) -> XCUIApplication {
        let app = launch(
            locale: locale, mode: .keepStore,
            extraArguments: [
                "-babytabs-now", "2026-11-20T09:20:00+01:00", "-babytabs-seed-sleep-history", "asleep",
                "-babytabs-night-mode", nightMode ? "YES" : "NO", "-babytabs-monitor-demo", scenario,
                "-babytabs-fake-notification-auth", notifications,
            ] + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"] : []) + extra)
        waitForHome(app)
        return app
    }

    private func openPicker(_ app: XCUIApplication) {
        app.buttons["monitorButton"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["monitorSheet"].waitForExistence(timeout: 10))
    }

    private func listen(_ app: XCUIApplication) {
        openPicker(app)
        let station = app.buttons["listenToStation"]
        XCTAssertTrue(station.waitForExistence(timeout: 10))
        station.tap()
    }

    private func wait(_ app: XCUIApplication, for id: String, timeout: TimeInterval = 15) {
        XCTAssertTrue(app.descendants(matching: .any)[id].waitForExistence(timeout: timeout), "no \(id)")
    }

    private var notification: XCUIElement {
        XCUIApplication(bundleIdentifier: "com.apple.springboard").otherElements["NotificationShortLookView"]
    }

    private func startStation(_ app: XCUIApplication) {
        openPicker(app)
        scrollTo(app.buttons["becomeBabyStation"], in: app)
        app.buttons["becomeBabyStation"].tap()
        scrollTo(app.buttons["startBabyStation"], in: app)
        app.buttons["startBabyStation"].tap()
        wait(app, for: "stopBabyStation")
    }

    func testParentFlow() {
        let app = start()
        openPicker(app)
        wait(app, for: "listenToStation")
        shot(app, "ac1-picker-ready-en")
        app.buttons["listenToStation"].tap()
        wait(app, for: "roomLevel")
        shot(app, "ac2-parent-quiet-en")
        app.buttons["muteAlertsButton"].tap()
        app.buttons["High"].tap()
        shot(app, "ac3-parent-muted-high-en")
        dismissSheet(app)
        wait(app, for: "monitorBanner")
        shot(app, "ac3-banner-muted-en")
        app.buttons["monitorBanner"].tap()
        app.buttons["muteAlertsButton"].tap()
        app.buttons["listenNowButton"].tap()
        shot(app, "ac3-parent-listen-now-en")
        app.buttons["listenNowButton"].tap()
        dismissSheet(app)
        shot(app, "ac4-banner-quiet-en")
        app.buttons["quickAction-sleep"].tap()
        wait(app, for: "monitorRow")
        shot(app, "drawer-monitor-row-en")
    }

    func testLive() {
        let app = start("live")
        listen(app)
        wait(app, for: "lastTrigger")
        shot(app, "ac2-parent-live-en")
    }

    func testLostAndDismissed() {
        let app = start("lost")
        listen(app)
        waitForReconnecting(app)
        shot(app, "parent-reconnecting-en")
        dismissSheet(app)
        wait(app, for: "monitorBanner")
        shot(app, "banner-reconnecting-en")
        app.buttons["monitorBanner"].tap()
        wait(app, for: "dismissAlarm", timeout: 30)
        // Sliding in at the same moment; wait for it rather than catch it halfway.
        _ = notification.waitForExistence(timeout: 5)
        shot(app, "ac6-parent-lost-en")
        app.buttons["dismissAlarm"].tap()
        dismissSheet(app)
        wait(app, for: "monitorBanner")
        shot(app, "ac6-banner-lost-en")
    }

    /// SWF-179: its own launch, as the state lasts only until the alarm.
    func testReconnectingInTheSleepDrawerSwedish() {
        let app = start("lost", locale: "sv")
        listen(app)
        waitForReconnecting(app)
        dismissSheet(app)
        app.buttons["quickAction-sleep"].tap()
        wait(app, for: "monitorRow")
        shot(app, "drawer-reconnecting-sv")
        XCTAssertTrue(app.buttons["monitorRow"].label.contains("Försöker ansluta igen"), "no longer reconnecting")
    }

    private func waitForReconnecting(_ app: XCUIApplication) {
        let state = app.staticTexts.matching(identifier: "monitorState")
            .matching(NSPredicate(format: "label IN %@", ["Trying to reconnect", "Försöker ansluta igen"]))
        XCTAssertTrue(state.firstMatch.waitForExistence(timeout: 15), "never reconnecting")
    }

    func testEnded() {
        let app = start("stopped")
        listen(app)
        wait(app, for: "monitorEndReason")
        shot(app, "ac2-parent-ended-en")
    }

    func testHouseholdDeletedWhileListening() {
        let app = start()
        listen(app)
        wait(app, for: "roomLevel")
        dismissSheet(app)
        openSettings(app)
        app.buttons["settingsHouseholdRow"].tap()
        let delete = app.buttons["deleteHouseholdButton"]
        scrollTo(delete, in: app)
        delete.tap()
        app.alerts.buttons["confirmDeleteHouseholdButton"].firstMatch.tap()
        wait(app, for: "monitorHouseholdLost")
        // The notification says the same and covers it.
        _ = notification.waitForExistence(timeout: 5)
        XCTAssertTrue(notification.waitForNonExistence(timeout: 15))
        shot(app, "edge-household-deleted-en")
        app.buttons["closeMonitorHouseholdLost"].tap()
    }

    func testProblemsWhileListening() {
        var app = start("lowVolume", locale: "sv")
        listen(app)
        wait(app, for: "monitorLowVolume")
        shot(app, "edge-low-volume-sv")
        dismissSheet(app)
        wait(app, for: "monitorBanner")
        shot(app, "edge-low-volume-banner-sv")
        app = start("paused")
        listen(app)
        wait(app, for: "monitorExplanation")
        shot(app, "edge-microphone-paused-en")
        app = start("busy")
        listen(app)
        wait(app, for: "monitorEndReason")
        shot(app, "edge-busy-en")
    }

    func testProblemsInThePicker() {
        for (scenario, id) in [
            ("none", "searchingForStation"), ("update", "stationNeedsUpdate"), ("denied", "monitorNetworkDenied"),
        ] {
            let app = start(scenario)
            openPicker(app)
            wait(app, for: id)
            shot(app, "edge-picker-\(scenario)-en")
        }
        let app = start(extra: ["-babytabs-monitor-microphone", "denied"])
        openPicker(app)
        app.buttons["becomeBabyStation"].tap()
        app.buttons["startBabyStation"].tap()
        wait(app, for: "monitorMicrophoneDenied")
        shot(app, "edge-microphone-denied-en")
    }

    func testStation() {
        let app = start()
        openPicker(app)
        app.buttons["becomeBabyStation"].tap()
        wait(app, for: "startBabyStation")
        shot(app, "station-start-en")
        app.buttons["startBabyStation"].tap()
        wait(app, for: "stopBabyStation")
        shot(app, "station-en")
        app.buttons["closeBabyStation"].tap()
        wait(app, for: "monitorBanner")
        shot(app, "station-banner-en")
        app.buttons["soundsButton"].tap()
        wait(app, for: "soundsBlocked")
        shot(app, "ac7-sounds-blocked-en")
        dismissSheet(app)
        app.buttons["quickAction-sleep"].tap()
        wait(app, for: "monitorRow")
        shot(app, "ac7-drawer-blocked-en")
    }

    func testSwedishLargeText() {
        let app = start(locale: "sv", large: true)
        openPicker(app)
        wait(app, for: "listenToStation")
        shot(app, "ac8-picker-sv-xxxl")
        app.buttons["listenToStation"].tap()
        wait(app, for: "roomLevel")
        shot(app, "ac8-parent-sv-xxxl")
        dismissSheet(app)
        wait(app, for: "monitorBanner")
        shot(app, "ac8-today-sv-xxxl")
        app.buttons["quickAction-sleep"].tap()
        wait(app, for: "monitorRow")
        shot(app, "ac8-drawer-sv-xxxl")
    }

    /// The tallest state: it scrolls to the last button.
    func testLostSwedishLargeText() {
        let app = start("lost", locale: "sv", large: true, notifications: "denied")
        listen(app)
        wait(app, for: "dismissAlarm", timeout: 30)
        shot(app, "ac8-parent-lost-sv-xxxl")
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -400)))
        XCTAssertTrue(app.buttons["stopMonitoring"].isHittable, "can't reach the last button")
        shot(app, "ac8-parent-lost-sv-xxxl-scrolled")
    }

    func testStationSwedishLargeText() {
        let app = start(locale: "sv", large: true)
        startStation(app)
        shot(app, "ac8-station-sv-xxxl")
    }

    func testUltraDimAndSwedish() {
        var app = start(nightMode: true)
        openPicker(app)
        wait(app, for: "listenToStation")
        shot(app, "ac8-picker-dim")
        app.buttons["listenToStation"].tap()
        wait(app, for: "roomLevel")
        shot(app, "ac8-parent-dim")
        dismissSheet(app)
        wait(app, for: "monitorBanner")
        shot(app, "ac8-today-dim")
        app = start(locale: "sv")
        listen(app)
        wait(app, for: "roomLevel")
        shot(app, "ac8-parent-sv")
        app.buttons["stopMonitoring"].tap()
        app.buttons["becomeBabyStation"].tap()
        wait(app, for: "startBabyStation")
        shot(app, "ac8-station-start-sv")
        app.buttons["startBabyStation"].tap()
        wait(app, for: "stopBabyStation")
        shot(app, "ac8-station-sv")
    }

    /// AC8: four buttons beside a long name, one baby and then the baby menu.
    func testLongName() {
        let app = launch(locale: "sv", mode: .reset)
        type("Alex", into: app.textFields["nameField"])
        app.buttons["continueButton"].tap()
        type("Maximiliana-Josefina", into: app.textFields["babyNameField"])
        shot(app, "long-name-form")
        app.buttons["addBabyButton"].tap()
        wait(app, for: "monitorButton")
        shot(app, "ac8-long-name-sv")
        for id in ["monitorButton", "soundsButton", "trendsButton", "accountButton"] {
            XCTAssertTrue(app.buttons[id].isHittable, "\(id) is off screen")
        }
    }

    /// AC1 with two simulators: this one uses the store and port of a baby station that already runs on
    /// another (`ios/AGENTS.md`). `TEST_RUNNER_BABYTABS_MONITOR_PORT` turns it on.
    func testListensToAnotherSimulator() throws {
        guard let port = ProcessInfo.processInfo.environment["BABYTABS_MONITOR_PORT"] else {
            throw XCTSkip("needs a baby station on another simulator")
        }
        let app = launch(
            mode: .keepStore,
            extraArguments: ["-babytabs-monitor-port", port, "-babytabs-fake-notification-auth", "granted"])
        openPicker(app)
        wait(app, for: "listenToStation")
        shot(app, "ac1-two-simulators-picker")
        app.buttons["listenToStation"].tap()
        wait(app, for: "roomLevel")
        shot(app, "ac1-two-simulators-connected")
        // The test tone is loud for 3 s of every 13.
        let loud = NSPredicate(format: "value == %@", "Above the trigger")
        let level = app.descendants(matching: .any)["roomLevel"]
        XCTAssertEqual(XCTWaiter().wait(for: [expectation(for: loud, evaluatedWith: level)], timeout: 25), .completed)
        shot(app, "ac1-two-simulators-live")
    }
}
