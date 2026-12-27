import XCTest

/// SWF-175 and SWF-196 evidence: the tray with its buttons in each state, and the sheets it opens, in English,
/// Swedish and night mode. The other iPhone is `DemoMonitorNetwork`.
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
    func testFewerKindsNight() { fewerKinds("sv", night: true) }
    func testTrayEnglish() { tray("en") }
    func testTrayNight() { tray("sv", night: true) }
    func testTroubleEnglish() { trouble("en") }
    func testTroubleNight() { trouble("sv", night: true) }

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

    /// Vitamin D given, the timeline's end, a sleep of over an hour and a feed after 12 minutes.
    private func tray(_ locale: String, night on: Bool = false) {
        func shot(_ app: XCUIApplication, _ name: String) { self.shot(app, "\(name)-\(on ? "night" : locale)") }
        var app = launch(
            locale: locale, mode: .seedSample,
            extraArguments: ["-babytabs-now", "2026-12-09T14:30:00+01:00"] + night(on))
        waitForHome(app)
        let vitaminD = app.buttons["quickAction-vitaminD"]
        vitaminD.tap()
        expectation(for: NSPredicate(format: "isEnabled == false AND value != ''"), evaluatedWith: vitaminD)
        waitForExpectations(timeout: 10)
        shot(app, "today-vitamin-d-given")
        for _ in 0..<4 { app.swipeUp() }
        let rows = app.buttons.matching(identifier: "timelineRow")
        let last = rows.element(boundBy: rows.count - 1)
        XCTAssertLessThanOrEqual(last.frame.maxY, vitaminD.frame.minY, "the tray covers the last row")
        shot(app, "today-scrolled")
        app.terminate()

        app = launch(
            locale: locale, mode: .keepStore,
            extraArguments: ["-babytabs-now", "2026-11-20T11:10:00+01:00", "-babytabs-seed-sleep-history", "asleep"]
                + night(on))
        waitForHome(app)
        shot(app, "today-long-sleep")
        app.terminate()

        app = launch(
            locale: locale, mode: .seedEmptyBaby,
            extraArguments: ["-babytabs-now", "2026-12-09T14:30:00+01:00"] + night(on))
        waitForHome(app)
        tap("quickAction-feed", in: app, then: "startLeftButton")
        tap("startLeftButton", in: app, then: "pauseButton")
        app.terminate()
        app = launch(
            locale: locale, mode: .keepStore,
            extraArguments: ["-babytabs-now", "2026-12-09T14:42:10+01:00"] + night(on))
        waitForHome(app)
        XCTAssertTrue(app.buttons["runningBreastfeedRow"].waitForExistence(timeout: 10), "nothing running")
        shot(app, "today-feeding-12-min")
    }

    /// Room's dot, once the other iPhone stops answering.
    private func trouble(_ locale: String, night on: Bool = false) {
        let app = launch(
            locale: locale, mode: .seedSample,
            extraArguments: [
                "-babytabs-now", "2026-12-09T14:30:00+01:00", "-babytabs-monitor-demo", "lost",
                "-babytabs-fake-notification-auth", "granted",
            ] + night(on))
        waitForHome(app)
        tap("roomButton", in: app, then: "listenToBaby")
        tap("listenToBaby", in: app, then: "listenToStation")
        app.buttons["listenToStation"].tap()
        dismissSheet(app)
        let room = app.buttons["roomButton"]
        expectation(
            for: NSPredicate(format: "value CONTAINS %@ OR value CONTAINS %@", "Reconnecting", "Ansluter igen"),
            evaluatedWith: room)
        waitForExpectations(timeout: 30)
        shot(app, "today-trouble-\(on ? "night" : locale)")
    }

    private func fewerKinds(_ locale: String, night on: Bool = false) {
        let app = launch(
            locale: locale, mode: .seedSample,
            extraArguments: ["-babytabs-now", "2026-12-09T14:30:00+01:00"] + night(on))
        waitForHome(app)
        for (toggles, name) in [
            (["trackDiaperToggle"], "diaper-off"),
            (["trackVitaminDToggle"], "two-off"),
            (["trackSleepToggle", "trackFeedToggle"], "all-off"),
        ] {
            openSettings(app)
            app.buttons["settingsTrackingRow"].tap()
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
            shot(app, "today-\(name)-\(on ? "night" : locale)")
            assertEqualSlots(app, name)
        }
    }

    /// Equal slots of at most 96 pt, centered together.
    private func assertEqualSlots(_ app: XCUIApplication, _ name: String) {
        let buttons = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH 'quickAction-' OR identifier == 'roomButton'")
        ).allElementsBoundByIndex
        let frames = buttons.map(\.frame)
        for frame in frames {
            XCTAssertEqual(frame.width, frames[0].width, accuracy: 0.5, "\(name): \(frames)")
            XCTAssertLessThanOrEqual(frame.width, 96.1, "\(name): \(frames)")
        }
        let (left, right) = (frames.map(\.minX).min()!, frames.map(\.maxX).max()!)
        XCTAssertEqual((left + right) / 2, app.frame.midX, accuracy: 0.5, "\(name): \(frames)")
    }
}
