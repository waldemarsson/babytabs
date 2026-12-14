import XCTest

/// SWF-69: the Reminders section on Settings home (all on in English and Swedish, sleep gated,
/// notifications denied) and the real notifications with their buttons
/// (`-babytabs-reminder-demo nap|vitamind`).
@MainActor
final class ReminderScreenshots: LocalUITestCase {
    private let allOn = [
        "-babytabs-fake-notification-auth", "granted", "-babytabs-reminder-nap", "YES", "-babytabs-reminder-bedtime",
        "YES", "-babytabs-reminder-vitamind", "YES",
    ]

    private func showReminders(_ app: XCUIApplication, step: String) {
        waitForHome(app)
        openSettings(app)
        let time = app.datePickers["reminderVitaminDTime"]
        scrollTo(time, in: app)
        XCTAssertTrue(time.exists, "\(step): no Reminders section")
    }

    func testRemindersSettings() {
        for locale in ["en", "sv"] {
            let app = launch(locale: locale, extraArguments: allOn)
            showReminders(app, step: locale)
            XCTAssertEqual(app.switches["reminderNapToggle"].value as? String, "1", "\(locale): nap toggle off")
            shot(app, "ac1-settings-\(locale)")
            app.terminate()
        }

        let gated = launch(locale: "en", extraArguments: allOn + ["-babytabs-nap-prediction", "<false/>"])
        showReminders(gated, step: "gated")
        XCTAssertTrue(gated.staticTexts["remindersSleepGated"].exists, "gated: no footer")
        shot(gated, "ac1-settings-en-sleep-gated")
        gated.terminate()

        let denied = launch(locale: "en", extraArguments: ["-babytabs-fake-notification-auth", "denied"])
        showReminders(denied, step: "denied")
        let nap = denied.switches["reminderNapToggle"]
        nap.switches.firstMatch.tap()
        let openSettings = denied.buttons["remindersOpenSettings"]
        scrollTo(openSettings, in: denied)
        XCTAssertTrue(openSettings.exists, "denied: no row")
        XCTAssertEqual(nap.value as? String, "0", "denied: the toggle stayed on")
        shot(denied, "ac2-settings-en-denied")
    }

    /// Real notifications: the simulator's Notification Center won't open a long-pressed notification, so each launch
    /// fires one live banner (`-babytabs-reminder-demo`, 12 s out), taps *Allow*, and pulls the banner down.
    func testDeliveredNotifications() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        func label(_ text: String) -> XCUIElement {
            springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        }
        /// Waits for the banner, pulls it down into the expanded notification and checks a button.
        func expandBanner(_ body: String, button: String, shot name: String, step: String) {
            let banner = springboard.descendants(matching: .any).matching(identifier: "NotificationShortLookView")
                .matching(NSPredicate(format: "label CONTAINS %@", body)).firstMatch
            XCTAssertTrue(banner.waitForExistence(timeout: 20), "\(step): no banner")
            let top = banner.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            top.press(forDuration: 0.2, thenDragTo: banner.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 4)))
            XCTAssertTrue(label(button).waitForExistence(timeout: 5), "\(step): no \(button) button")
            shot(springboard, name)
            // A one-time simulator tip sheet can sit over the bottom half.
            let tip = springboard.buttons["Continue"]
            if tip.exists { tip.tap() }
            springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75)).tap()
        }
        for (locale, kind) in [("en", "vitamind"), ("en", "nap"), ("sv", "nap")] {
            let app = launch(locale: locale, extraArguments: ["-babytabs-reminder-demo", kind])
            let allow = springboard.alerts.buttons["Allow"]
            if allow.waitForExistence(timeout: 5) { allow.tap() }
            waitForHome(app)
            XCUIDevice.shared.press(.home)
            if kind == "vitamind" {
                expandBanner(
                    "daily vitamin D", button: "Log Vitamin D", shot: "ac8-vitamind-actions-en", step: "en vitamin D")
            } else {
                expandBanner(
                    locale == "en" ? "next nap window" : "nästa tupplursfönster",
                    button: locale == "en" ? "Start sleep" : "Starta sömn", shot: "ac8-nap-actions-\(locale)",
                    step: "\(locale) nap")
            }
            XCUIDevice.shared.press(.home)
            app.terminate()
        }
    }
}
