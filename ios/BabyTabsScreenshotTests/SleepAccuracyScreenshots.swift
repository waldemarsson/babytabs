import XCTest

/// SWF-71 evidence: the Night sleep switch on the running-sleep drawer and on Edit sleep. Seeded
/// sleep (naps 09:00, 12:45, 16:30; night 19:30–06:30).
@MainActor
final class SleepAccuracyScreenshots: LocalUITestCase {
    private func launch(_ scenario: String, at time: String, locale: String, followsDevice: Bool = false)
        -> XCUIApplication
    {
        let app = launch(
            locale: locale, mode: .keepStore, followsDeviceTimeZone: followsDevice,
            extraArguments: [
                "-babytabs-now", "2026-11-20T\(time):00+01:00", "-babytabs-seed-sleep-history", scenario,
            ])
        waitForHome(app)
        return app
    }

    private func flip(_ toggle: XCUIElement, to value: String) {
        toggle.switches.firstMatch.tap()
        expectation(for: NSPredicate(format: "value == %@", value), evaluatedWith: toggle)
        waitForExpectations(timeout: 10)
    }

    /// AC4: a running 14:00 sleep reads as a nap; switched on, it is the night. Then Edit sleep on
    /// the 09:00 nap. English and Swedish.
    func testNightSleepSwitch() {
        for locale in ["en", "sv"] {
            let app = launch("awake", at: "14:10", locale: locale)
            app.buttons["quickAction-sleep"].press(forDuration: 1.0)
            app.buttons["sleepMenu-started10m"].tap()
            app.buttons["runningSleepRow"].tap()
            let night = app.switches["nightSleepToggle"]
            XCTAssertTrue(night.waitForExistence(timeout: 10))
            XCTAssertEqual(night.value as? String, "0")
            shot(app, "ac4-running-sheet-nap-\(locale)")
            flip(night, to: "1")
            shot(app, "ac4-running-sheet-night-\(locale)")
            app.buttons["stopSleepButton"].tap()
            dismissSheet(app)

            let rows = app.buttons.matching(identifier: "timelineRow")
            XCTAssertTrue(rows.element(boundBy: 1).waitForExistence(timeout: 10))
            rows.element(boundBy: 1).tap()
            let edit = app.switches["nightSleepToggle"]
            XCTAssertTrue(edit.waitForExistence(timeout: 10))
            flip(edit, to: "1")
            shot(app, "ac4-edit-sleep-night-\(locale)")
            app.terminate()
        }
    }

    /// AC6: the Sleep plan's leap note (the seeded baby is near leap 5). English and Swedish.
    func testSleepPlanLeapNote() {
        for locale in ["en", "sv"] {
            let app = launch("awake", at: "10:30", locale: locale)
            sleepWindowLabel(app, contains: locale == "en" ? "Next nap" : "Nästa")
            sleepCard(app).tap()
            let note = app.descendants(matching: .any)["sleepPlanLeapNote"]
            XCTAssertTrue(note.waitForExistence(timeout: 10))
            shot(app, "ac6-sleep-plan-leap-\(locale)")
            app.terminate()
        }
    }

    /// AC7: Settings › Display & time with "Follow device timezone" off and on (the test plans run
    /// in Pacific/Auckland).
    func testFollowDeviceTimeZoneSetting() {
        for (on, locale) in [(false, "en"), (true, "en"), (true, "sv")] {
            let app = launch("awake", at: "10:30", locale: locale, followsDevice: on)
            openSettings(app)
            let toggle = app.switches["followDeviceTimeZoneToggle"]
            scrollTo(app.staticTexts["timeZoneFooter"], in: app)
            XCTAssertEqual(toggle.value as? String, on ? "1" : "0")
            shot(app, "ac7-settings-\(on ? "on" : "off")-\(locale)")
            app.terminate()
        }
    }
}
