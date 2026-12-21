import XCTest

/// SWF-115 evidence: Ultra-Dim on every sheet and pushed screen, and switched live inside Settings.
@MainActor
final class UltraDimScreenshots: LocalUITestCase {
    private let dim = ["-babytabs-night-mode", "YES"]
    private let sampleNow = ["-babytabs-now", "2026-12-09T14:30:00+01:00"]

    private var importArguments: [String] {
        let fixture = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "BabyTabsTests/Fixtures/sample-backup.json")
        return ["-babytabs-import-file", fixture.path]
    }

    private func row(_ app: XCUIApplication, containing text: String) -> XCUIElement {
        let row = app.buttons.matching(identifier: "timelineRow")
            .matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
        scrollTo(row, in: app)
        XCTAssertTrue(row.waitForExistence(timeout: 10), "no \(text) row")
        return row
    }

    /// AC3: Feed, Breastfeed running and paused, Bottle, Diaper and Edit event.
    func testLogSheets() {
        // The real clock: the running drawer's timer doesn't follow a pinned `-babytabs-now`.
        let app = launch(locale: "en", mode: .seedSample, extraArguments: dim)
        waitForHome(app)
        shot(app, "dim-today")

        app.buttons["quickAction-breastfeed"].tap()
        XCTAssertTrue(app.buttons["startLeftButton"].waitForExistence(timeout: 10), "no feed sheet")
        shot(app, "dim-feed-start")
        app.buttons["startLeftButton"].tap()
        XCTAssertTrue(app.buttons["pauseButton"].waitForExistence(timeout: 10), "no running drawer")
        shot(app, "dim-breastfeed-running")
        app.buttons["pauseButton"].tap()
        XCTAssertTrue(app.buttons["resumeButton"].waitForExistence(timeout: 10), "no paused drawer")
        shot(app, "dim-breastfeed-paused")
        app.buttons["finishButton"].tap()
        dismissSheet(app)

        app.buttons["quickAction-bottle"].tap()
        let preset = app.buttons["preset-90"]
        XCTAssertTrue(preset.waitForExistence(timeout: 10), "no bottle sheet")
        preset.tap()
        shot(app, "dim-bottle-preset")
        app.buttons["customAmountButton"].tap()
        XCTAssertTrue(app.textFields["customAmountField"].waitForExistence(timeout: 10), "no custom amount")
        shot(app, "dim-bottle-custom")
        dismissSheet(app)
        dismissSheet(app)

        app.buttons["quickAction-diaper"].tap()
        XCTAssertTrue(app.buttons["diaper-pee-small"].waitForExistence(timeout: 10), "no diaper sheet")
        shot(app, "dim-diaper")
        dismissSheet(app)

        for (kind, name) in [("Both", "diaper"), ("45 min", "sleep"), ("L10", "breastfeed")] {
            row(app, containing: kind).tap()
            XCTAssertTrue(app.buttons["editSaveButton"].waitForExistence(timeout: 10), "no edit sheet")
            shot(app, "dim-edit-\(name)")
            if name == "breastfeed" {
                app.swipeUp()
                shot(app, "dim-edit-\(name)-segments")
            }
            app.buttons["editCancelButton"].tap()
        }
    }

    /// AC3: the Sleep plan's strip and legend, Compare, and What-if.
    func testSleepPlan() {
        let awake = launchSleep("awake", at: "12:00")
        sleepCard(awake).tap()
        XCTAssertTrue(
            awake.descendants(matching: .any)["sleepPlanDayStrip"].waitForExistence(timeout: 10), "no day strip")
        shot(awake, "dim-plan")
        let compare = awake.switches["sleepPlanCompareToggle"]
        scrollTo(compare, in: awake)
        compare.switches.firstMatch.tap()
        XCTAssertTrue(awake.buttons["sleepPlanCompareUse"].waitForExistence(timeout: 10), "no Use this")
        shot(awake, "dim-plan-compare")
        awake.terminate()

        let asleep = launchSleep("asleep", at: "09:40")
        sleepCard(asleep).tap()
        let chip = asleep.buttons["sleepPlanWhatIf-15"]
        scrollTo(chip, in: asleep)
        chip.tap()
        XCTAssertTrue(
            asleep.descendants(matching: .any)["sleepPlanWhatIfBedtime"].waitForExistence(timeout: 10), "no preview")
        asleep.swipeUp()
        shot(asleep, "dim-plan-whatif")
    }

    /// A seeded sleep scenario (`LocalSeed`) on a fixed clock, with Ultra-Dim on.
    private func launchSleep(_ scenario: String, at time: String) -> XCUIApplication {
        let app = launch(
            locale: "en", mode: .keepStore,
            extraArguments: [
                "-babytabs-now", "2026-11-20T\(time):00+01:00", "-babytabs-seed-sleep-history", scenario,
            ] + dim)
        waitForHome(app)
        return app
    }

    /// AC3, AC4: Trends (weight with its sheets, sleep, breastfeeding) and Development.
    func testTrendsAndDevelopment() {
        let app = launch(locale: "en", mode: .seedSample, extraArguments: sampleNow + dim)
        waitForHome(app)
        app.buttons["trendsButton"].tap()
        let weightRows = app.buttons.matching(identifier: "weightRow")
        XCTAssertTrue(weightRows.firstMatch.waitForExistence(timeout: 10), "no weight list")
        shot(app, "dim-trends-weight")
        app.buttons["addWeightButton"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["logWeightSheet"].waitForExistence(timeout: 10), "no log weight")
        shot(app, "dim-log-weight")
        dismissSheet(app)
        weightRows.firstMatch.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["editWeightSheet"].waitForExistence(timeout: 10), "no edit weight")
        shot(app, "dim-edit-weight")
        dismissSheet(app)
        app.segmentedControls["chartsTabs"].buttons.element(boundBy: 2).tap()
        XCTAssertTrue(app.descendants(matching: .any)["historyChart"].waitForExistence(timeout: 10), "no feed chart")
        shot(app, "dim-trends-breastfeeding")
        goBack(app)

        let devCard = app.buttons["developmentCard"]
        XCTAssertTrue(devCard.waitForExistence(timeout: 10), "no development card")
        devCard.tap()
        XCTAssertTrue(
            app.staticTexts["developmentDisclaimer"].waitForExistence(timeout: 10), "no Development")
        shot(app, "dim-development")
        app.swipeUp()
        shot(app, "dim-development-2")
        app.terminate()

        let sleep = launch(
            locale: "en", mode: .keepStore,
            extraArguments: [
                "-babytabs-now", "2026-11-20T14:00:00+01:00", "-babytabs-seed-sleep-history", "pattern",
            ] + dim)
        waitForHome(sleep)
        sleep.buttons["trendsButton"].tap()
        sleep.segmentedControls["chartsTabs"].buttons.element(boundBy: 1).tap()
        let chart = sleep.descendants(matching: .any)["sleepPatternChart"]
        XCTAssertTrue(chart.waitForExistence(timeout: 10), "no pattern chart")
        chart.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.62)).tap()
        shot(sleep, "dim-trends-sleep")
        sleep.swipeUp()
        shot(sleep, "dim-trends-sleep-totals")
    }

    /// AC4, AC5: Settings and its screens in Ultra-Dim, the import preview, and the switch flipped live.
    func testSettings() {
        let app = launch(
            locale: "en", mode: .seedSample,
            extraArguments: sampleNow + importArguments + ["-babytabs-night-mode", "NO"])
        waitForHome(app)
        openSettings(app)
        let toggle = app.switches["nightModeToggle"]
        scrollTo(toggle, in: app)
        shot(app, "dim-settings-live-off")
        toggle.switches.firstMatch.tap()
        expectation(for: NSPredicate(format: "value == '1'"), evaluatedWith: toggle)
        waitForExpectations(timeout: 10)
        shot(app, "dim-settings-live-on")
        app.swipeDown()
        app.swipeDown()
        shot(app, "dim-settings-home")

        app.buttons["settingsAccountRow"].tap()
        XCTAssertTrue(app.navigationBars.buttons.firstMatch.waitForExistence(timeout: 10), "no Account")
        shot(app, "dim-account")
        goBack(app)

        app.buttons["settingsHouseholdRow"].tap()
        let importButton = app.buttons["importBackupButton"]
        scrollTo(importButton, in: app)
        shot(app, "dim-household")
        app.swipeUp()
        shot(app, "dim-household-2")
        importButton.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["importPreviewNew"].waitForExistence(timeout: 10), "no import preview")
        shot(app, "dim-import-preview")
        app.buttons["cancelImportButton"].tap()
        goBack(app)

        app.buttons["settingsBabiesRow"].tap()
        let baby = app.buttons["babyCard-Freja"]
        XCTAssertTrue(baby.waitForExistence(timeout: 10), "no Babies")
        shot(app, "dim-babies")
        baby.tap()
        XCTAssertTrue(app.buttons["saveBabyButton"].waitForExistence(timeout: 10), "no Edit baby")
        shot(app, "dim-edit-baby")
        app.swipeUp()
        shot(app, "dim-edit-baby-2")
        app.terminate()

        let sv = launch(locale: "sv", mode: .keepStore, extraArguments: sampleNow)
        waitForHome(sv)
        openSettings(sv)
        let svToggle = sv.switches["nightModeToggle"]
        scrollTo(svToggle, in: sv)
        sv.swipeUp()
        shot(sv, "dim-settings-footer-sv")
    }
}
