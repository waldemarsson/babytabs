import XCTest

/// SWF-220 evidence: solids in the Feed sheet, on Today and in Edit, and the feed types in Settings.
@MainActor
final class SolidsScreenshots: LocalUITestCase {
    func testEnglish() { capture("en") }
    func testSwedish() { capture("sv") }
    func testNight() { capture("sv", night: true) }

    private func capture(_ locale: String, night: Bool = false) {
        let app = launch(
            locale: locale, mode: .seedSample,
            extraArguments: [
                "-babytabs-now", "2026-12-09T14:30:00+01:00", "-babytabs-night-mode", night ? "YES" : "NO",
            ])
        waitForHome(app)
        func shot(_ name: String) { self.shot(app, "\(name)-\(night ? "night" : locale)") }
        func openFeed(then id: String) {
            app.buttons["quickAction-feed"].tap()
            XCTAssertTrue(app.buttons[id].waitForExistence(timeout: 10), "no \(id)")
        }
        let rows = app.buttons.matching(identifier: "timelineRow")
        func log(_ size: String, note: String? = nil) {
            let count = rows.count
            openFeed(then: "solids-\(size)")
            if let note { type(note, into: app.textFields["noteField"]) }
            app.buttons["solids-\(size)"].tap()
            expectation(for: NSPredicate(format: "count == %d", count + 1), evaluatedWith: rows)
            waitForExpectations(timeout: 10)
        }

        openFeed(then: "solids-taste")
        shot("ac1-feed")
        dismissSheet(app)
        log("taste")
        log("large", note: locale == "en" ? "Banana and porridge" : "Banan och gröt")
        shot("ac4-ac5-today")
        rows.firstMatch.tap()
        XCTAssertTrue(app.buttons["solids-large"].waitForExistence(timeout: 10), "no edit sheet")
        shot("ac7-edit")
        app.buttons["editCancelButton"].tap()

        openSettings(app)
        scrollTo(app.buttons["settingsTrackingRow"], in: app)
        app.buttons["settingsTrackingRow"].tap()
        XCTAssertTrue(app.switches["feedTypeToggle-bottle"].waitForExistence(timeout: 10), "no feed types")
        shot("ac8-settings")
        turnOff("bottle", in: app)
        goBack(app)
        goBack(app)
        openFeed(then: "solids-taste")
        shot("ac9-feed-bottle-off")
        dismissSheet(app)

        openSettings(app)
        scrollTo(app.buttons["settingsTrackingRow"], in: app)
        app.buttons["settingsTrackingRow"].tap()
        turnOff("solids", in: app)
        shot("ac11-last-type")
        app.terminate()

        // On the real clock, which the drawer's timer follows. Only Breastfeeding is still on.
        let real = launch(
            locale: locale, mode: .keepStore, extraArguments: ["-babytabs-night-mode", night ? "YES" : "NO"])
        waitForHome(real)
        real.buttons["quickAction-feed"].tap()
        XCTAssertTrue(real.buttons["startLeftButton"].waitForExistence(timeout: 10), "no feed sheet")
        self.shot(real, "ac9-feed-only-breast-\(night ? "night" : locale)")
        real.buttons["startLeftButton"].tap()
        XCTAssertTrue(real.buttons["finishButton"].waitForExistence(timeout: 10), "nothing runs")
        XCTAssertFalse(real.buttons["logBottleButton"].exists, "the drawer still logs a bottle")
        self.shot(real, "ac9-drawer-bottle-off-\(night ? "night" : locale)")
    }

    private func turnOff(_ type: String, in app: XCUIApplication) {
        let toggle = app.switches["feedTypeToggle-\(type)"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10), "no \(type) switch")
        toggle.switches.firstMatch.tap()
        expectation(for: NSPredicate(format: "value == '0'"), evaluatedWith: toggle)
        waitForExpectations(timeout: 10)
    }
}
