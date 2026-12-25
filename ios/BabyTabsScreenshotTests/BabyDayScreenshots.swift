import XCTest

/// SWF-173 evidence: the day from bedtime on Today, in the Sleep plan and in Trends, in Swedish and
/// English. Seeded sleep (naps 09:00, 12:45, 16:30; night 19:30–06:30) on 20 Nov 2026.
@MainActor
final class BabyDayScreenshots: LocalUITestCase {
    private func launch(_ scenario: String, at time: String, locale: String, nightMode: Bool = false)
        -> XCUIApplication
    {
        let app = launch(
            locale: locale, mode: .keepStore,
            extraArguments: [
                "-babytabs-now", "2026-11-20T\(time):00+01:00", "-babytabs-seed-sleep-history", scenario,
                "-babytabs-night-mode", nightMode ? "YES" : "NO",
            ])
        waitForHome(app)
        XCTAssertTrue(app.descendants(matching: .any)["sleepCardStats"].waitForExistence(timeout: 10), "no stats")
        return app
    }

    /// AC1, AC5, AC13, AC11: 12:00 after a night and after none, the Sleep plan and Trends.
    func testDay() {
        for locale in ["sv", "en"] {
            let app = launch("awake", at: "12:00", locale: locale)
            shot(app, "ac1-today-1200-\(locale)")
            sleepCard(app).tap()
            XCTAssertTrue(
                app.descendants(matching: .any)["sleepPlanTodaySplit"].waitForExistence(timeout: 10), "no split line")
            shot(app, "ac13-sleep-plan-\(locale)")
            dismissSheet(app)
            app.buttons["trendsButton"].tap()
            app.segmentedControls["chartsTabs"].buttons.element(boundBy: 1).tap()
            XCTAssertTrue(
                app.descendants(matching: .any)["sleepPatternChart"].waitForExistence(timeout: 10), "no pattern chart")
            scrollTo(app.staticTexts["sleepTodaySoFar"], in: app)
            shot(app, "ac11-trends-sleep-\(locale)")
            app.terminate()

            let unlogged = launch("unloggedNight", at: "12:00", locale: locale)
            shot(unlogged, "ac5-no-night-\(locale)")
            unlogged.terminate()
        }
    }

    /// AC2, AC3, AC9: 03:00 in Ultra-Dim, awake again, and one day back.
    func testTonight() {
        for locale in ["sv", "en"] {
            let app = launch("splitNight", at: "03:00", locale: locale, nightMode: true)
            let wakings = app.descendants(matching: .any)["sleepStatWakings"]
            XCTAssertTrue(wakings.label.contains("1"), wakings.label)
            shot(app, "ac2-tonight-0300-\(locale)")
            app.buttons["previousDayButton"].tap()
            let day = app.staticTexts["dayLabel"]
            expectation(for: NSPredicate(format: "label CONTAINS %@", "19"), evaluatedWith: day)
            waitForExpectations(timeout: 10)
            shot(app, "ac9-day-before-\(locale)")
            app.terminate()
        }
    }

    /// AC9: in bed at 19:40, the calendar allows tomorrow's date and one day back is still today.
    func testEvening() {
        let app = launch("evening", at: "19:40", locale: "sv")
        app.buttons["quickAction-sleep"].tap()
        let day = app.staticTexts["dayLabel"]
        expectation(for: NSPredicate(format: "label == %@", "I natt"), evaluatedWith: day)
        waitForExpectations(timeout: 10)
        app.buttons["calendarButton"].tap()
        XCTAssertTrue(app.datePickers["dayCalendar"].waitForExistence(timeout: 10), "no calendar")
        shot(app, "ac9-evening-calendar-sv")
        dismissSheet(app)
        app.buttons["previousDayButton"].tap()
        expectation(for: NSPredicate(format: "label BEGINSWITH %@", "Idag, 20"), evaluatedWith: day)
        waitForExpectations(timeout: 10)
        shot(app, "ac9-evening-day-before-sv")
    }
}
