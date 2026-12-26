import XCTest

/// SWF-114: the baby's Night window (English and Swedish, default and customized).
@MainActor
final class NightWindowScreenshots: LocalUITestCase {
    func testNightWindowSettings() {
        for locale in ["en", "sv"] {
            let app = launch(locale: locale, mode: .seedSample)
            waitForHome(app, baby: "Freja")
            openSettings(app)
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

            app.terminate()
        }
    }
}
