import XCTest

/// SWF-175 evidence: the bar with Feed and Room in each state, and the sheets it opens, in English, Swedish and
/// night mode. The other iPhone is `DemoMonitorNetwork`.
@MainActor
final class BottomBarScreenshots: LocalUITestCase {
    func testLogSheetsEnglish() { logSheets("en") }
    func testLogSheetsSwedish() { logSheets("sv") }
    func testLogSheetsNight() { logSheets("sv", night: true) }
    func testRoomEnglish() { room("en") }
    func testRoomSwedish() { room("sv") }
    func testRoomNight() { room("sv", night: true) }
    func testFewerKindsEnglish() { fewerKinds("en") }
    func testFewerKindsSwedish() { fewerKinds("sv") }

    private func night(_ on: Bool) -> [String] { ["-babytabs-night-mode", on ? "YES" : "NO"] }

    private func tap(_ id: String, in app: XCUIApplication, then next: String) {
        app.buttons[id].tap()
        XCTAssertTrue(app.descendants(matching: .any)[next].waitForExistence(timeout: 15), "\(id): no \(next)")
    }

    private func logSheets(_ locale: String, night on: Bool = false) {
        let app = launch(
            locale: locale, mode: .seedSample,
            extraArguments: ["-babytabs-now", "2026-12-09T14:30:00+01:00"] + night(on))
        waitForHome(app)
        func shot(_ name: String) { self.shot(app, "\(name)-\(on ? "night" : locale)") }
        shot("today-awake")
        tap("quickAction-feed", in: app, then: "startLeftButton")
        shot("feed")
        tap("customAmountButton", in: app, then: "customAmountField")
        type("75", into: app.textFields["customAmountField"])
        shot("feed-other")
        dismissSheet(app)
        dismissSheet(app)
        tap("quickAction-feed", in: app, then: "logTimeRow")
        app.buttons["logTimeRow"].tap()
        let wheels = app.pickerWheels
        XCTAssertTrue(wheels.firstMatch.waitForExistence(timeout: 10), "no time wheels")
        wheels.element(boundBy: wheels.count - 2).adjust(toPickerWheelValue: "12")
        app.buttons["logTimeRow"].tap()
        shot("feed-time")
        dismissSheet(app)
        tap("quickAction-diaper", in: app, then: "diaper-pee-small")
        shot("diaper")
        dismissSheet(app)
        app.terminate()
        feeding(locale, night: on)
    }

    /// On the real clock, which the running side's timer follows.
    private func feeding(_ locale: String, night on: Bool) {
        let app = launch(locale: locale, mode: .seedEmptyBaby, extraArguments: night(on))
        waitForHome(app)
        func shot(_ name: String) { self.shot(app, "\(name)-\(on ? "night" : locale)") }
        tap("quickAction-feed", in: app, then: "startLeftButton")
        tap("startLeftButton", in: app, then: "pauseButton")
        shot("feeding")
        tap("logBottleButton", in: app, then: "preset-60")
        shot("feeding-bottle")
        dismissSheet(app)
        XCTAssertTrue(app.buttons["runningBreastfeedRow"].waitForExistence(timeout: 10), "nothing running")
        shot("today-feeding")
    }

    private func room(_ locale: String, night on: Bool = false) {
        let app = launch(
            locale: locale, mode: .keepStore,
            extraArguments: [
                "-babytabs-now", "2026-11-20T09:40:00+01:00", "-babytabs-seed-sleep-history", "asleep",
                "-babytabs-fake-notification-auth", "granted",
            ] + night(on))
        waitForHome(app)
        func shot(_ name: String) { self.shot(app, "\(name)-\(on ? "night" : locale)") }
        shot("today-asleep")
        tap("quickAction-sleep", in: app, then: "stopSleepButton")
        shot("sleep")
        tap("soundsRow", in: app, then: "roomSheet")
        shot("room")
        app.buttons["soundPlayButton"].tap()
        expectation(
            for: NSPredicate(format: "label MATCHES %@", ".*(left|kvar)"),
            evaluatedWith: app.staticTexts["soundPlayStatus"])
        waitForExpectations(timeout: 10)
        shot("room-playing")
        dismissSheet(app)
        shot("today-sound-timer")
        tap("roomButton", in: app, then: "listenToBaby")
        app.buttons["soundPlayButton"].tap()
        tap("listenToBaby", in: app, then: "listenToStation")
        shot("room-search")
        tap("listenToStation", in: app, then: "roomLevel")
        dismissSheet(app)
        XCTAssertTrue(app.buttons["monitorBanner"].waitForExistence(timeout: 10), "no banner")
        shot("today-monitor")
        tap("roomButton", in: app, then: "monitorRow")
        shot("room-monitor-on")
        tap("monitorRow", in: app, then: "stopMonitoring")
        tap("stopMonitoring", in: app, then: "leaveWithBaby")
        tap("leaveWithBaby", in: app, then: "startBabyStation")
        shot("room-leave")
        tap("startBabyStation", in: app, then: "closeBabyStation")
        tap("closeBabyStation", in: app, then: "monitorBanner")
        tap("roomButton", in: app, then: "soundPlayStatus")
        shot("room-baby-station")
    }

    private func fewerKinds(_ locale: String) {
        let app = launch(
            locale: locale, mode: .seedSample, extraArguments: ["-babytabs-now", "2026-12-09T14:30:00+01:00"])
        waitForHome(app)
        for (toggles, name) in [
            (["trackFeedToggle", "trackVitaminDToggle"], "two-off"),
            (["trackSleepToggle", "trackDiaperToggle"], "all-off"),
        ] {
            openSettings(app)
            app.buttons["settingsHouseholdRow"].tap()
            for id in toggles {
                let toggle = app.switches[id]
                XCTAssertTrue(toggle.waitForExistence(timeout: 10), "no \(id)")
                scrollTo(toggle, in: app)
                toggle.switches.firstMatch.tap()
                expectation(for: NSPredicate(format: "value == '0'"), evaluatedWith: toggle)
                waitForExpectations(timeout: 10)
            }
            goBack(app)
            goBack(app)
            waitForHome(app)
            shot(app, "today-\(name)-\(locale)")
        }
    }
}
