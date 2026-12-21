import XCTest

/// SWF-114: Edit baby's Night window (English and Swedish, default and customized) and Settings ›
/// Display & time with Ultra-Dim following the baby, then on this iPhone's own times.
@MainActor
final class NightWindowScreenshots: LocalUITestCase {
    func testNightWindowSettings() {
        for locale in ["en", "sv"] {
            let app = launch(locale: locale, mode: .seedSample)
            waitForHome(app, baby: "Freja")
            openSettings(app)
            app.buttons["settingsBabiesRow"].tap()
            app.buttons["babyCard-Freja"].tap()
            XCTAssertTrue(app.buttons["nightWindowStart"].waitForExistence(timeout: 10), "\(locale): no section")
            app.swipeUp()
            shot(app, "ac7-edit-baby-default-\(locale)")
            for (id, time) in [("nightWindowStart", "19:00"), ("nightWindowEnd", "08:00")] {
                let picker = app.buttons[id]
                picker.tap()
                if id == "nightWindowEnd" { shot(app, "ac7-end-menu-\(locale)") }
                let option = app.buttons[time].firstMatch
                XCTAssertTrue(option.waitForExistence(timeout: 10), "\(locale): no \(time)")
                option.tap()
            }
            let reset = app.buttons["nightWindowReset"]
            scrollTo(reset, in: app)
            XCTAssertTrue(reset.exists, "\(locale): no reset once customized")
            shot(app, "ac7-edit-baby-custom-\(locale)")
            app.buttons["saveBabyButton"].tap()
            XCTAssertTrue(app.buttons["babyCard-Freja"].waitForExistence(timeout: 10), "\(locale): not saved")
            goBack(app)

            let schedule = app.switches["nightModeScheduleToggle"]
            scrollTo(schedule, in: app)
            schedule.switches.firstMatch.tap()
            let follows = app.descendants(matching: .any)["nightModeFollowsBaby"]
            scrollTo(follows, in: app)
            XCTAssertTrue(follows.label.contains("19:00–08:00"), "\(locale): \(follows.label)")
            shot(app, "ac6-display-follows-\(locale)")
            let custom = app.switches["nightModeCustomToggle"]
            custom.switches.firstMatch.tap()
            let from = app.datePickers["nightModeFrom"]
            scrollTo(from, in: app)
            XCTAssertTrue(from.exists, "\(locale): no From row on own times")
            shot(app, "ac6-display-custom-\(locale)")
            app.terminate()
        }
    }
}
