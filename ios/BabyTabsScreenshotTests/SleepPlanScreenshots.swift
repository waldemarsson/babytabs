import XCTest

/// The Sleep card, the Sleep plan and the nap prediction switch, in English and Swedish.
@MainActor
final class SleepPlanScreenshots: LocalUITestCase {
    /// SWF-30 AC8: the awake line and the Sleep plan listing the rest of the day.
    func testSleepPlan() {
        for locale in ["en", "sv"] {
            let app = launch(sleep: "awake", at: "10:30", locale: locale)
            sleepWindowLabel(app, contains: locale == "en" ? "Next nap" : "Nästa tupplur")
            shot(app, "ac8-awake-\(locale)")
            sleepCard(app).tap()
            XCTAssertTrue(
                app.descendants(matching: .any)["sleepPlanBedtime"].waitForExistence(timeout: 10), "no Sleep Plan")
            shot(app, "ac8-sleep-plan-\(locale)")
            app.terminate()
        }
    }

    /// SWF-59 AC7: no sleep since 10:15 and it's 21:40: no track on the Sleep card (SWF-78), the notice
    /// in the Sleep plan.
    func testNoSleepNotice() {
        for locale in ["en", "sv"] {
            let app = launch(sleep: "awake", at: "21:40", locale: locale)
            let header = app.descendants(matching: .any)["sleepCardHeader"]
            XCTAssertTrue(header.waitForExistence(timeout: 10), "no Sleep card header")
            let since = locale == "en" ? "since 10:15" : "sedan 10:15"
            XCTAssertTrue(header.label.contains(since), header.label)
            XCTAssertFalse(app.descendants(matching: .any)["sleepTrack"].exists, "a track under noSleepSince")
            shot(app, "swf59-ac7-notice-\(locale)")
            sleepCard(app).tap()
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
