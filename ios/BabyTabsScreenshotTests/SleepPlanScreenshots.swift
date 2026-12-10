import XCTest

/// The nap prediction line, the Sleep plan and the nap prediction switch, in English and Swedish.
@MainActor
final class SleepPlanScreenshots: LocalUITestCase {
    /// SWF-30 AC8: the awake line and the Sleep plan listing the rest of the day.
    func testSleepPlan() {
        for locale in ["en", "sv"] {
            let app = launch(sleep: "awake", at: "10:30", locale: locale)
            predictionLine(app, contains: locale == "en" ? "Next nap" : "Nästa tupplur")
            shot(app, "ac8-awake-\(locale)")
            app.buttons["sleepPredictionLine"].tap()
            XCTAssertTrue(
                app.descendants(matching: .any)["sleepPlanBedtime"].waitForExistence(timeout: 10), "no Sleep Plan")
            shot(app, "ac8-sleep-plan-\(locale)")
            app.terminate()
        }
    }

    /// SWF-59 AC7: no sleep since 10:15 and it's 21:40: the notice on the line and in the Sleep plan.
    func testNoSleepNotice() {
        for locale in ["en", "sv"] {
            let app = launch(sleep: "awake", at: "21:40", locale: locale)
            predictionLine(
                app, contains: locale == "en" ? "No sleep logged since 10:15" : "Ingen sömn loggad sedan 10:15")
            shot(app, "swf59-ac7-notice-\(locale)")
            app.buttons["sleepPredictionLine"].tap()
            XCTAssertTrue(
                app.descendants(matching: .any)["sleepPlanNoSleepSince"].waitForExistence(timeout: 10),
                "no notice in the Sleep Plan")
            shot(app, "swf59-ac7-sleep-plan-\(locale)")
            app.terminate()
        }
    }

    /// SWF-59 AC9: the switch and its footer in Swedish.
    func testNapPredictionSwitchInSwedish() {
        let app = launch(sleep: "awake", at: "10:30", locale: "sv")
        openSettings(app)
        app.buttons["settingsHouseholdRow"].tap()
        let control = app.switches["napPredictionToggle"]
        scrollTo(control, in: app)
        XCTAssertTrue(control.label.contains("Tupplursprognos"), control.label)
        XCTAssertTrue(
            app.staticTexts["Visar när nästa tupplur och läggdags troligen blir. Gäller bara den här iPhonen."].exists)
        shot(app, "swf59-ac9-settings-sv")
    }
}
