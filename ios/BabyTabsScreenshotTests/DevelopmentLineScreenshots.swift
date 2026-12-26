import XCTest

/// SWF-189: Today with the development line, after its ✕, and with the age as a link.
@MainActor
final class DevelopmentLineScreenshots: LocalUITestCase {
    func testEnglish() { capture("en") }
    func testSwedish() { capture("sv") }
    func testNightMode() { capture("sv", night: true) }

    /// Week 10, with leap 3 a week off.
    private func capture(_ locale: String, night: Bool = false) {
        let app = launch(
            locale: locale, mode: .seedSample,
            extraArguments: [
                "-babytabs-now", "2026-12-09T14:30:00+01:00", "-babytabs-night-mode", night ? "YES" : "NO",
            ])
        waitForHome(app)
        let name = night ? "night" : locale
        XCTAssertTrue(app.buttons["developmentCard"].waitForExistence(timeout: 10), "no Development line")
        shot(app, "swf189-line-\(name)")
        dismissLine(app)
        shot(app, "swf189-dismissed-\(name)")
    }

    func testBelowTheMonitorStrip() {
        let app = launch(sleep: "asleep", at: "09:20", locale: "sv")
        app.buttons["roomButton"].tap()
        let listen = app.buttons["listenToBaby"]
        XCTAssertTrue(listen.waitForExistence(timeout: 10), "no Listen")
        listen.tap()
        let station = app.buttons["listenToStation"]
        XCTAssertTrue(station.waitForExistence(timeout: 10), "no station")
        station.tap()
        XCTAssertTrue(app.staticTexts["monitorState"].waitForExistence(timeout: 10), "not listening")
        dismissSheet(app)
        let banner = app.buttons["monitorBanner"]
        XCTAssertTrue(banner.waitForExistence(timeout: 10), "no strip")
        let line = app.buttons["developmentCard"]
        XCTAssertLessThanOrEqual(banner.frame.maxY, line.frame.minY, "the line isn't below the strip")
        XCTAssertLessThanOrEqual(line.frame.maxY, sleepCard(app).frame.minY, "the line isn't above the Sleep card")
        shot(app, "swf189-monitor-strip")
    }

    /// The age is below the name here, and each keeps its own tap up to where they meet.
    func testLongNameWithTwoBabies() {
        let app = launch(sleep: "twoBabies", at: "10:30", locale: "sv")
        openSettings(app)
        let row = app.buttons["babyCard-Freja"]
        XCTAssertTrue(row.waitForExistence(timeout: 10), "no baby row")
        row.tap()
        let field = app.textFields["babyNameField"]
        XCTAssertTrue(field.waitForExistence(timeout: 10), "no name field")
        // At its end, so the old name is what gets deleted.
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 5) + "Maximiliana-Josefina")
        app.buttons["saveBabyButton"].tap()
        XCTAssertTrue(app.buttons["settingsAccountRow"].waitForExistence(timeout: 10), "not saved")
        goBack(app)
        let age = app.buttons["babyAge"]
        XCTAssertTrue(age.waitForExistence(timeout: 10), "no age link")
        let picker = app.descendants(matching: .any)["babyPicker"]
        XCTAssertGreaterThanOrEqual(age.frame.height, 44, "the age is \(age.frame)")
        XCTAssertGreaterThanOrEqual(age.frame.minY, picker.frame.midY, "age \(age.frame) name \(picker.frame)")
        shot(app, "swf189-long-name")

        picker.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.9)).tap()
        let other = app.buttons["babyOption-Rowan"]
        XCTAssertTrue(other.waitForExistence(timeout: 10), "the name's lower edge didn't open the picker")
        other.tap()
        let selected = NSPredicate(format: "label == 'Rowan'")
        expectation(for: selected, evaluatedWith: picker)
        waitForExpectations(timeout: 10)
        // Side by side with a short name.
        picker.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        let back = app.buttons["babyOption-Maximiliana-Josefina"]
        XCTAssertTrue(back.waitForExistence(timeout: 10), "the name's end didn't open the picker")
        back.tap()
        expectation(for: NSPredicate(format: "label != 'Rowan'"), evaluatedWith: picker)
        waitForExpectations(timeout: 10)

        dismissLine(app)
        for dy in [0.1, 0.95] {
            age.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: dy)).tap()
            XCTAssertTrue(
                app.staticTexts["nowSection"].waitForExistence(timeout: 10), "\(dy) of the age didn't open Development")
            goBack(app)
            XCTAssertTrue(age.waitForExistence(timeout: 10), "not back on Today")
        }
    }

    private func dismissLine(_ app: XCUIApplication) {
        let line = app.buttons["developmentCard"]
        app.buttons["dismissDevelopment"].tap()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: line)
        waitForExpectations(timeout: 10)
    }
}
