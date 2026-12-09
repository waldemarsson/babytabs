import XCTest

/// SWF-57: Today's read-only status block (one row per kind) in place of the status cards, Next nap
/// card and summary card. Logging stays in the quick-action bar.
final class TodayStatusUITests: LocalUITestCase {
    private static let sampleNow = ["-babytabs-now", "2026-12-09T14:30:00+01:00"]

    /// AC1: the timeline starts at least 100 pt higher than with the cards (512 pt on an iPhone 17 with the sample seed).
    /// SWF-59 moved the nap prediction out of the sleep row into its own line (mockup 2, ~40 pt), so
    /// the guard is now 460 pt (455 pt measured).
    func testTimelineStartsHigherThanWithTheCards() {
        let app = launch(locale: "en", mode: .seedSample, extraArguments: Self.sampleNow)
        waitForHome(app)
        let timeline = app.descendants(matching: .any)["timeline"]
        XCTAssertTrue(timeline.waitForExistence(timeout: 10))
        let top = timeline.frame.minY
        print("SWF-57 timeline minY: \(top)")
        shot(app, "ac1-today")
        XCTAssertLessThanOrEqual(top, 460, "timeline starts at \(top) pt")
    }

    private func row(_ kind: String, in app: XCUIElement) -> XCUIElement {
        app.descendants(matching: .any)["status-\(kind)"]
    }

    /// AC2: tapping a status row logs nothing and opens nothing.
    func testStatusRowsAreReadOnly() {
        let app = launch(locale: "en", mode: .seedSample, extraArguments: Self.sampleNow)
        waitForHome(app)
        XCTAssertTrue(row("sleep", in: app).waitForExistence(timeout: 10))
        let rows = app.buttons.matching(identifier: "timelineRow")
        let before = rows.count
        for kind in ["sleep", "feed", "diaper", "vitaminD"] {
            let status = row(kind, in: app)
            XCTAssertTrue(status.exists, "no \(kind) row")
            status.tap()
            for sheet in ["logSheet", "runningDrawer", "sleepPlanSheet"] {
                XCTAssertFalse(app.descendants(matching: .any)[sheet].waitForExistence(timeout: 1), "\(kind) row opened \(sheet)")
            }
        }
        XCTAssertEqual(rows.count, before, "a status row logged an event")
        XCTAssertFalse(app.buttons["runningSleepRow"].exists)
        XCTAssertTrue(row("vitaminD", in: app).label.contains("Not given"))
    }

    /// AC4: a running sleep and a running breastfeed fill their rows; AC6 for the running row too.
    func testRunningSessionsShowInTheirRows() {
        let asleep = launch(locale: "en", mode: .keepStore, extraArguments: [
            "-babytabs-now", "2026-11-20T09:40:00+01:00", "-babytabs-seed-sleep-history", "asleep",
        ])
        waitForHome(asleep)
        XCTAssertTrue(row("sleep", in: asleep).waitForExistence(timeout: 10))
        XCTAssertTrue(row("sleep", in: asleep).label.contains("Asleep"), row("sleep", in: asleep).label)
        XCTAssertTrue(asleep.buttons["sleepPredictionLine"].label.contains("Expected wake"), asleep.buttons["sleepPredictionLine"].label)
        shot(asleep, "ac4-asleep")
        asleep.terminate()

        let app = launch(locale: "en", mode: .seedEmptyBaby)
        waitForHome(app)
        app.buttons["quickAction-breastfeed"].tap()
        let startLeft = app.buttons["startLeftButton"]
        XCTAssertTrue(startLeft.waitForExistence(timeout: 10))
        startLeft.tap()
        XCTAssertTrue(app.buttons["switchSideButton"].waitForExistence(timeout: 10))
        dismissSheet(app)
        let feed = row("feed", in: app)
        expectation(for: NSPredicate(format: "label CONTAINS %@", "Left"), evaluatedWith: feed)
        waitForExpectations(timeout: 10)
        shot(app, "ac4-breastfeed")
    }

    /// AC6: an untracked kind has no row; AC7: a past day shows only its totals.
    func testOnlyTrackedKindsAndPastDayTotals() {
        let app = launch(locale: "en", mode: .seedSample, extraArguments: Self.sampleNow)
        waitForHome(app)
        app.buttons["previousDayButton"].tap()
        expectation(for: NSPredicate(format: "label BEGINSWITH %@", "Yesterday"), evaluatedWith: app.staticTexts["dayLabel"])
        waitForExpectations(timeout: 10)
        // The seeded yesterday has a bottle and a diaper: their totals, no "ago", no sleep or vitamin D.
        XCTAssertTrue(row("feed", in: app).waitForExistence(timeout: 10))
        XCTAssertFalse(row("feed", in: app).label.contains("ago"), row("feed", in: app).label)
        // VoiceOver names the kind once, though the row shows its name in place of a status.
        XCTAssertEqual(row("feed", in: app).label.components(separatedBy: "Feed").count, 2, row("feed", in: app).label)
        XCTAssertTrue(row("diaper", in: app).exists)
        XCTAssertFalse(row("sleep", in: app).exists)
        XCTAssertFalse(row("vitaminD", in: app).exists)
        XCTAssertFalse(app.buttons["sleepPredictionLine"].exists)
        shot(app, "ac7-past-day")
        app.buttons["nextDayButton"].tap()

        openSettings(app)
        app.buttons["settingsHouseholdRow"].tap()
        for toggle in ["trackFeedToggle", "trackDiaperToggle", "trackVitaminDToggle"] {
            let control = app.switches[toggle]
            scrollTo(control, in: app)
            control.switches.firstMatch.tap()
            expectation(for: NSPredicate(format: "value == '0'"), evaluatedWith: control)
            waitForExpectations(timeout: 10)
        }
        goBack(app)
        goBack(app)
        XCTAssertTrue(row("sleep", in: app).waitForExistence(timeout: 10))
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: row("feed", in: app))
        waitForExpectations(timeout: 10)
        XCTAssertFalse(row("diaper", in: app).exists)
        XCTAssertFalse(row("vitaminD", in: app).exists)
        shot(app, "ac6-only-sleep")
    }

    /// AC8: Swedish, and the largest non-accessibility text size.
    func testSwedishAndLargeText() {
        let sv = launch(locale: "sv", mode: .seedSample, extraArguments: Self.sampleNow)
        waitForHome(sv)
        XCTAssertTrue(row("feed", in: sv).waitForExistence(timeout: 10))
        XCTAssertTrue(row("feed", in: sv).label.contains("matningar"), row("feed", in: sv).label)
        shot(sv, "ac8-sv")
        sv.terminate()

        let large = launch(locale: "sv", mode: .seedSample, extraArguments: Self.sampleNow + [
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL",
        ])
        waitForHome(large)
        XCTAssertTrue(row("feed", in: large).waitForExistence(timeout: 10))
        shot(large, "ac8-sv-xxxlarge")
    }
}
