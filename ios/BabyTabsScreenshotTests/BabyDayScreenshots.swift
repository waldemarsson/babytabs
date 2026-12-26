import XCTest

/// SWF-187 evidence: calendar days on Today, in the Sleep plan and in Trends, in Swedish and English.
/// Seeded sleep (naps 09:00, 12:45, 16:30; night 19:30–06:30) on 20 Nov 2026.
@MainActor
final class BabyDayScreenshots: LocalUITestCase {
    private func launch(_ scenario: String, at time: String, day: Int = 20, locale: String, nightMode: Bool = false)
        -> XCUIApplication
    {
        let app = launch(
            locale: locale, mode: .keepStore,
            extraArguments: [
                "-babytabs-now", "2026-11-\(day)T\(time):00+01:00", "-babytabs-seed-sleep-history", scenario,
                "-babytabs-night-mode", nightMode ? "YES" : "NO",
            ])
        waitForHome(app)
        XCTAssertTrue(app.descendants(matching: .any)["sleepCardStats"].waitForExistence(timeout: 10), "no stats")
        return app
    }

    private func total(_ app: XCUIApplication, contains text: String) {
        let total = app.descendants(matching: .any)["sleepStatTotal"]
        XCTAssertTrue(total.label.contains(text), total.label)
    }

    /// AC1, AC4, AC12–15: 12:00 after a night and after none, the Sleep plan and Trends with today's row tapped.
    func testDay() {
        for locale in ["sv", "en"] {
            let app = launch("awake", at: "12:00", locale: locale)
            total(app, contains: locale == "sv" ? "7 h 45 min" : "7h 45m")
            shot(app, "ac1-today-1200-\(locale)")
            sleepCard(app).tap()
            XCTAssertTrue(
                app.descendants(matching: .any)["sleepPlanDayStrip"].waitForExistence(timeout: 10), "no day strip")
            shot(app, "ac12-sleep-plan-\(locale)")
            dismissSheet(app)
            app.buttons["trendsButton"].tap()
            let pattern = app.descendants(matching: .any)["sleepPatternChart"]
            XCTAssertTrue(pattern.waitForExistence(timeout: 10), "no pattern chart")
            pattern.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.98)).tap()
            expectation(
                for: NSPredicate(format: "label CONTAINS %@", locale == "sv" ? "7 h 45 min" : "7h 45m"),
                evaluatedWith: app.staticTexts["patternDetail"])
            waitForExpectations(timeout: 10)
            shot(app, "ac15-trends-pattern-\(locale)")
            scrollTo(app.staticTexts["sleepTodaySoFar"], in: app)
            shot(app, "ac14-trends-bars-\(locale)")
            app.terminate()

            let unlogged = launch("unloggedNight", at: "12:00", locale: locale)
            shot(unlogged, "ac4-no-night-\(locale)")
            unlogged.terminate()
        }
    }

    /// AC2, AC3, AC6, AC9: asleep since 19:30, at 23:00 and at 01:30 in Ultra-Dim, then yesterday.
    func testNight() {
        for locale in ["sv", "en"] {
            let evening = launch("bedtime", at: "23:00", locale: locale)
            total(evening, contains: locale == "sv" ? "11 h 15 min" : "11h 15m")
            shot(evening, "ac2-today-2300-\(locale)")
            evening.terminate()

            let app = launch("bedtime", at: "01:30", day: 21, locale: locale, nightMode: true)
            total(app, contains: locale == "sv" ? "1 h 30 min" : "1h 30m")
            shot(app, "ac3-today-0130-\(locale)")
            app.buttons["previousDayButton"].tap()
            let day = app.staticTexts["dayLabel"]
            expectation(for: NSPredicate(format: "label CONTAINS %@", "20"), evaluatedWith: day)
            waitForExpectations(timeout: 10)
            shot(app, "ac6-yesterday-at-0130-\(locale)")
            app.terminate()
        }
    }

    /// AC9: asleep at 23:00, the calendar's last date is still today's.
    func testCalendarInTheEvening() {
        let app = launch("bedtime", at: "23:00", locale: "sv")
        app.buttons["calendarButton"].tap()
        XCTAssertTrue(app.datePickers["dayCalendar"].waitForExistence(timeout: 10), "no calendar")
        shot(app, "ac9-evening-calendar-sv")
    }
}
