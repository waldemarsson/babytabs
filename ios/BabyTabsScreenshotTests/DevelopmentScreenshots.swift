import XCTest

/// SWF-184: Development with this week first, in English and Swedish, and week 10 in Ultra-Dim.
@MainActor
final class DevelopmentScreenshots: LocalUITestCase {
    func testEnglish() { capture("en") }
    func testSwedish() { capture("sv") }

    /// Freja is born 70 days before 9 December 2026 and has no due date; later days keep the store.
    private func capture(_ locale: String) {
        var app = open(locale, day: "2026-12-09", mode: .seedSample, night: true)
        shot(app, "ac10-week10-night-\(locale)")
        let coming = app.descendants(matching: .any)["leapRow-3"].firstMatch
        coming.tap()
        XCTAssertTrue(app.buttons["leapAction-3"].waitForExistence(timeout: 10), "AC10: the leap didn't open")
        shot(app, "ac10-coming-leap-night-\(locale)")
        app.terminate()

        app = open(locale, day: "2026-12-09")
        shot(app, "ac1-week10-\(locale)")
        let showAll = app.buttons["showAllButton"]
        scrollTo(showAll, in: app)
        showAll.tap()
        shot(app, "ac3-show-all-\(locale)")
        scrollTo(app.buttons["developmentAddDueDateButton"], in: app)
        shot(app, "ac6-due-date-\(locale)")
        app.buttons["developmentAddDueDateButton"].tap()
        XCTAssertTrue(app.buttons["saveBabyButton"].waitForExistence(timeout: 10), "AC6: not the baby's page")
        app.terminate()

        // Day 130: week 18 and leap 4.
        app = open(locale, day: "2027-02-07")
        shot(app, "ac2-leap-now-\(locale)")
        let earlier = app.descendants(matching: .any)["leapRow-3"].firstMatch
        scrollTo(earlier, in: app)
        earlier.tap()
        XCTAssertTrue(app.buttons["leapAction-3"].waitForExistence(timeout: 10), "AC4: the leap didn't open")
        app.swipeUp()
        shot(app, "ac4-earlier-leap-\(locale)")
        for _ in 0..<6 { app.swipeUp() }
        shot(app, "ac8-end-\(locale)")
        app.terminate()

        // Day 430: month 14 with leap 8 behind it.
        app = open(locale, day: "2027-12-04")
        shot(app, "ac1-month14-\(locale)")
        app.terminate()

        // Day 800: only leap 10, which ends when it is marked as done.
        app = open(locale, day: "2028-12-08")
        shot(app, "ac2-leap-without-note-\(locale)")
        let action = app.buttons["leapAction-10"]
        scrollTo(action, in: app)
        action.tap()
        let status = app.staticTexts["leapStatus-10"]
        expectation(
            for: NSPredicate(format: "label == %@", locale == "sv" ? "Pågår" : "In progress"), evaluatedWith: status)
        waitForExpectations(timeout: 10)
        action.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["allDone"].firstMatch.waitForExistence(timeout: 10), "AC9: no last note")
        shot(app, "ac9-after-last-note-\(locale)")
        app.terminate()
    }

    private func open(_ locale: String, day: String, mode: LaunchMode = .keepStore, night: Bool = false)
        -> XCUIApplication
    {
        let app = launch(
            locale: locale, mode: mode,
            extraArguments: ["-babytabs-now", "\(day)T14:30:00+01:00", "-babytabs-night-mode", night ? "YES" : "NO"])
        waitForHome(app)
        let card = app.buttons["developmentCard"]
        scrollTo(card, in: app)
        card.tap()
        let top = app.staticTexts["nowSection"]
        XCTAssertTrue(top.waitForExistence(timeout: 10), "\(locale) \(day): Development has no Now")
        return app
    }
}
