import XCTest

/// SWF-183: Settings home, Night mode, What we track, Caregivers and Time zone, in English and Swedish, and
/// the ones the spec names in night mode.
@MainActor
final class SettingsScreenshots: LocalUITestCase {
    private let allOn = [
        "-babytabs-fake-notification-auth", "granted", "-babytabs-reminder-nap", "YES", "-babytabs-reminder-bedtime",
        "YES", "-babytabs-reminder-vitamind", "YES",
    ]

    private func settings(
        _ locale: String, night: Bool = false, mode: LaunchMode = .seedSample, _ extra: [String] = []
    ) -> XCUIApplication {
        let app = launch(
            locale: locale, mode: mode,
            extraArguments: [
                "-babytabs-now", "2026-11-20T10:30:00+01:00", "-babytabs-night-mode", night ? "YES" : "NO",
            ]
                + extra)
        XCTAssertTrue(app.buttons["accountButton"].waitForExistence(timeout: 15), "\(locale): no Today")
        openSettings(app)
        return app
    }

    private func open(_ row: String, in app: XCUIApplication, showing id: String) {
        scrollTo(app.buttons[row], in: app)
        app.buttons[row].tap()
        XCTAssertTrue(app.descendants(matching: .any)[id].waitForExistence(timeout: 10), "\(row): no \(id)")
    }

    func testHomeEnglish() { home("en") }
    func testHomeSwedish() { home("sv") }

    private func home(_ locale: String) {
        var app = settings(locale)
        shot(app, "ac1-settings-reminders-off-\(locale)")
        app.terminate()

        app = settings(locale, allOn)
        XCTAssertEqual(app.switches["reminderNapToggle"].value as? String, "1", "\(locale): nap reminder off")
        shot(app, "ac3-settings-reminders-on-\(locale)")
        scrollTo(app.buttons["importBackupButton"], in: app)
        app.swipeUp()
        shot(app, "ac7-settings-end-\(locale)")
        open("settingsTrackingRow", in: app, showing: "trackSleepToggle")
        app.switches["trackSleepToggle"].switches.firstMatch.tap()
        goBack(app)
        // The saved choices are on, but can't work.
        let nap = app.switches["reminderNapToggle"]
        XCTAssertFalse(nap.isEnabled, "\(locale): nap reminder enabled without sleep")
        XCTAssertEqual(nap.value as? String, "0", "\(locale): nap reminder on without sleep")
        shot(app, "ac4-settings-sleep-off-\(locale)")
        open("settingsTrackingRow", in: app, showing: "trackSleepToggle")
        app.switches["trackSleepToggle"].switches.firstMatch.tap()
        goBack(app)
        expectation(for: NSPredicate(format: "value == '1'"), evaluatedWith: nap)
        waitForExpectations(timeout: 10)
        app.terminate()

        app = settings(locale, mode: .keepStore, ["-babytabs-seed-sleep-history", "twoBabies"])
        shot(app, "ac1-settings-two-babies-\(locale)")
        app.terminate()

        app = settings(locale, night: true, allOn)
        shot(app, "ac19-night-settings-\(locale)")
    }

    /// SWF-185: the result of an import, as the page shows it without scrolling.
    func testImportResult() {
        let source = URL(fileURLWithPath: #filePath)
        let backup = source.deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "BabyTabsTests/Fixtures/sample-backup.json")
        for locale in ["en", "sv"] {
            // This source file stands in for a file that isn't a backup.
            for (file, id) in [(backup, "importBackupDone"), (source, "importBackupError")] {
                let app = settings(locale, mode: .seedEmptyBaby, ["-babytabs-import-file", file.path])
                let button = app.buttons["importBackupButton"]
                scrollTo(button, in: app)
                button.tap()
                if file == backup {
                    let confirm = app.buttons["confirmImportButton"]
                    XCTAssertTrue(confirm.waitForExistence(timeout: 10), "\(locale): no import preview")
                    confirm.tap()
                }
                expectation(
                    for: NSPredicate(format: "exists == true AND isHittable == true"),
                    evaluatedWith: app.staticTexts[id])
                waitForExpectations(timeout: 10)
                shot(app, "swf185-\(id)-\(locale)")
                app.terminate()
            }
        }
    }

    func testNotificationsRefused() {
        // Refused before anything was on, and after: neither shows a switch that is on.
        for (name, extra) in [("before", []), ("after", ["-babytabs-reminder-nap", "YES"])] {
            let app = settings("en", ["-babytabs-fake-notification-auth", "denied"] + extra)
            let nap = app.switches["reminderNapToggle"]
            XCTAssertTrue(app.buttons["remindersOpenSettings"].waitForExistence(timeout: 10), "\(name): no row")
            nap.switches.firstMatch.tap()
            shot(app, "ac5-settings-refused-\(name)-en")
            XCTAssertEqual(nap.value as? String, "0", "\(name): the switch stayed on")
            XCTAssertFalse(app.buttons["reminderNapLeadPicker"].exists, "\(name): options while refused")
            app.terminate()
        }
    }

    func testNightModeAndTimeZone() {
        for locale in ["en", "sv"] {
            // Not `settings`: a launch argument would pin the choice.
            let app = launch(locale: locale, mode: .seedSample, extraArguments: ["-babytabs-now", noon])
            waitForHome(app)
            openSettings(app)
            open("settingsNightModeRow", in: app, showing: "nightModeExample")
            for mode in ["off", "always", "atNight"] {
                let choice = app.buttons["nightMode-\(mode)"]
                choice.tap()
                expectation(for: NSPredicate(format: "isSelected == true"), evaluatedWith: choice)
                waitForExpectations(timeout: 10)
                shot(app, "ac8-night-mode-\(mode)-\(locale)")
            }
            app.descendants(matching: .any)["nightModeExample"].tap()
            app.switches["nightModeFollowsBaby"].switches.firstMatch.tap()
            XCTAssertTrue(app.datePickers["nightModeTo"].waitForExistence(timeout: 10), "\(locale): no own hours")
            shot(app, "ac9-night-mode-own-hours-\(locale)")
            goBack(app)
            open("settingsTimeZoneRow", in: app, showing: "timeZoneFooter")
            shot(app, "ac6-time-zone-\(locale)")
            app.terminate()
        }
    }

    private let noon = "2026-11-20T12:00:00+01:00"

    func testTracking() {
        for (locale, night) in [("en", false), ("sv", false), ("sv", true)] {
            let name = night ? "night-\(locale)" : locale
            let app = settings(locale, night: night)
            open("settingsTrackingRow", in: app, showing: "trackSleepToggle")
            let highlight = app.switches["vitaminDWarningToggle"]
            if highlight.value as? String == "0" { highlight.switches.firstMatch.tap() }
            XCTAssertTrue(app.buttons["vitaminDWarningHourPicker"].waitForExistence(timeout: 10), "\(name): no From")
            shot(app, "ac11-tracking-on-\(name)")
            if !night {
                for id in [
                    "trackSleepToggle", "trackFeedToggle", "trackDiaperToggle", "trackVitaminDToggle",
                    "trackDevelopmentToggle",
                ] {
                    app.switches[id].switches.firstMatch.tap()
                    expectation(for: NSPredicate(format: "value == '0'"), evaluatedWith: app.switches[id])
                    waitForExpectations(timeout: 10)
                }
                XCTAssertFalse(highlight.exists, "\(name): highlight without vitamin D")
                XCTAssertTrue(app.staticTexts["nothingTracked"].exists, "\(name): no note")
                shot(app, "ac11-tracking-off-\(name)")
            }
            app.terminate()
        }
    }

    func testCaregivers() {
        for locale in ["en", "sv"] {
            for status in ["noAccount", "owner", "joined"] {
                // `noAccount` and the made-up households stand in for iCloud, which a simulator doesn't have.
                let app = launch(
                    locale: locale, mode: .seedSample, sync: true,
                    extraArguments: ["-babytabs-now", noon, "-babytabs-sync-status", status])
                waitForHome(app)
                openSettings(app)
                if status == "owner" { shot(app, "ac1-settings-shared-\(locale)") }
                open("settingsCaregiversRow", in: app, showing: "syncStatusRow")
                XCTAssertEqual(
                    app.buttons["inviteCaregiversButton"].exists, status != "joined", "\(status): invite button")
                shot(app, "ac13-caregivers-\(status)-\(locale)")
                app.terminate()
            }
        }
    }
}
