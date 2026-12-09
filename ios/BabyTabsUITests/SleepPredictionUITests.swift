import XCTest

/// SWF-30 AC8: the Next nap line (SWF-59: its own line above the status list) and Sleep Plan on Today, on a fixed clock (`-babytabs-now`) over
/// three weeks of seeded sleep (`-babytabs-seed-sleep-history`: naps 09:00, 12:45, 16:30; night 19:30–06:30).
final class SleepPredictionUITests: LocalUITestCase {
    private func launch(_ scenario: String, at time: String, on day: String = "2026-11-20", locale: String = "en") -> XCUIApplication {
        // November is CET (+01:00).
        let app = launch(locale: locale, mode: .keepStore, extraArguments: [
            "-babytabs-now", "\(day)T\(time):00+01:00", "-babytabs-seed-sleep-history", scenario,
        ])
        waitForHome(app)
        return app
    }

    private func card(_ app: XCUIApplication, contains text: String, timeout: TimeInterval = 10) -> XCUIElement {
        let card = app.buttons["sleepPredictionLine"]
        XCTAssertTrue(card.waitForExistence(timeout: timeout), "no Next nap line")
        expectation(for: NSPredicate(format: "label CONTAINS %@", text), evaluatedWith: card)
        waitForExpectations(timeout: timeout)
        return card
    }

    /// SWF-59 AC1/AC2: the prediction is its own line between the development line and the status
    /// list, the sleep row is one line, and tapping the line opens the Sleep plan.
    func testPredictionIsItsOwnLineAboveTheStatusList() {
        let app = launch("awake", at: "13:30")
        let line = card(app, contains: "Next nap")
        let list = app.descendants(matching: .any)["statusList"]
        let sleepRow = app.descendants(matching: .any)["status-sleep"]
        XCTAssertTrue(list.waitForExistence(timeout: 10))
        XCTAssertLessThanOrEqual(line.frame.maxY, list.frame.minY, "line \(line.frame) list \(list.frame)")
        XCTAssertFalse(sleepRow.label.contains("Next nap"), sleepRow.label)
        let development = app.descendants(matching: .any)["developmentCard"]
        if development.exists { XCTAssertLessThanOrEqual(development.frame.maxY, line.frame.minY) }
        shot(app, "swf59-ac1-awake-1330")
        line.tap()
        XCTAssertTrue(app.descendants(matching: .any)["sleepPlanSheet"].waitForExistence(timeout: 10), "no Sleep Plan")
        shot(app, "swf59-ac2-sleep-plan")
    }

    /// SWF-59 AC7: no sleep since 10:15 and it's 21:40: a notice, never a nap time hours ago.
    func testNoSleepLoggedLateInTheDayShowsANotice() {
        for locale in ["en", "sv"] {
            let app = launch("awake", at: "21:40", locale: locale)
            let line = card(app, contains: locale == "en" ? "No sleep logged since 10:15" : "Ingen sömn loggad sedan 10:15")
            XCTAssertFalse(line.label.contains(locale == "en" ? "Next nap" : "Nästa tupplur"), line.label)
            shot(app, "swf59-ac7-notice-\(locale)")
            line.tap()
            let notice = app.descendants(matching: .any)["sleepPlanNoSleepSince"]
            XCTAssertTrue(notice.waitForExistence(timeout: 10), "no notice in the Sleep Plan")
            XCTAssertFalse(app.descendants(matching: .any)["sleepPlanNap-0"].exists)
            XCTAssertFalse(app.descendants(matching: .any)["sleepPlanBedtime"].exists)
            XCTAssertFalse(app.descendants(matching: .any)["sleepPlanNoNaps"].exists)
            shot(app, "swf59-ac7-sleep-plan-\(locale)")
            app.terminate()
        }
    }

    /// SWF-59 AC5: the per-iPhone switch hides the line (the sleep row stays), survives a relaunch,
    /// and switching it back on shows the line again without one.
    func testNapPredictionSwitchHidesTheLine() {
        let app = launch("awake", at: "10:30")
        _ = card(app, contains: "Next nap")
        setNapPrediction(false, in: app)
        XCTAssertTrue(app.descendants(matching: .any)["status-sleep"].waitForExistence(timeout: 10))
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: app.buttons["sleepPredictionLine"])
        waitForExpectations(timeout: 10)
        shot(app, "swf59-ac5-today-off")
        app.terminate()

        let relaunched = launch(mode: .keepStore, extraArguments: ["-babytabs-now", "2026-11-20T10:30:00+01:00"])
        waitForHome(relaunched)
        XCTAssertTrue(relaunched.descendants(matching: .any)["status-sleep"].waitForExistence(timeout: 10))
        XCTAssertFalse(relaunched.buttons["sleepPredictionLine"].waitForExistence(timeout: 2), "the switch didn't survive a relaunch")
        setNapPrediction(true, in: relaunched)
        _ = card(relaunched, contains: "Next nap")
        shot(relaunched, "swf59-ac5-today-on")
    }

    /// SWF-59 AC9: the switch and its footer in Swedish.
    func testNapPredictionSwitchInSwedish() {
        let app = launch("awake", at: "10:30", locale: "sv")
        openSettings(app)
        app.buttons["settingsHouseholdRow"].tap()
        let control = app.switches["napPredictionToggle"]
        scrollTo(control, in: app)
        XCTAssertTrue(control.label.contains("Tupplursprognos"), control.label)
        XCTAssertTrue(app.staticTexts["Visar när nästa tupplur och läggdags troligen blir. Gäller bara den här iPhonen."].exists)
        shot(app, "swf59-ac9-settings-sv")
    }

    private func setNapPrediction(_ on: Bool, in app: XCUIApplication) {
        openSettings(app)
        app.buttons["settingsHouseholdRow"].tap()
        let control = app.switches["napPredictionToggle"]
        scrollTo(control, in: app)
        control.switches.firstMatch.tap()
        expectation(for: NSPredicate(format: "value == %@", on ? "1" : "0"), evaluatedWith: control)
        waitForExpectations(timeout: 10)
        shot(app, "swf59-ac5-settings-\(on ? "on" : "off")")
        goBack(app)
        goBack(app)
    }

    func testRunningNapShowsExpectedWake() {
        let app = launch("asleep", at: "09:30")
        _ = card(app, contains: "Expected wake")
        shot(app, "ac8-asleep")
    }

    func testPastTheWindowStaysCalm() {
        let app = launch("pastWindow", at: "13:30")
        let card = card(app, contains: "Past typical window")
        XCTAssertFalse(card.label.lowercased().contains("overdue"))
        shot(app, "ac8-past-window")
    }

    func testLateShortNapMovesBedtimeEarlier() {
        let app = launch("evening", at: "17:00")
        card(app, contains: "Bedtime").tap()
        shot(app, "ac8-evening-bedtime")
        // The reason line lives on the Sleep plan sheet (SWF-57 A3).
        XCTAssertTrue(app.staticTexts["Earlier bedtime instead of a late nap"].waitForExistence(timeout: 10))
    }

    func testSleepPlanSheetListsTheRestOfTheDay() {
        for locale in ["en", "sv"] {
            // Also the awake line itself, in both languages: one launch each instead of two.
            let app = launch("awake", at: "10:30", locale: locale)
            let card = card(app, contains: locale == "en" ? "Next nap" : "Nästa tupplur")
            XCTAssertTrue(card.label.contains(locale == "en" ? "In " : "Om "), card.label)
            shot(app, "ac8-awake-\(locale)")
            card.tap()
            let sheet = app.descendants(matching: .any)["sleepPlanSheet"]
            XCTAssertTrue(sheet.waitForExistence(timeout: 10), "no Sleep Plan")
            XCTAssertTrue(app.descendants(matching: .any)["sleepPlanNap-0"].exists)
            XCTAssertTrue(app.descendants(matching: .any)["sleepPlanNap-1"].label.contains(locale == "en" ? "Later nap" : "Senare tupplur"))
            XCTAssertTrue(app.descendants(matching: .any)["sleepPlanBedtime"].exists)
            XCTAssertTrue(app.descendants(matching: .any)["sleepPlanConfidence"].label.contains(locale == "en" ? "High" : "Hög"))
            if locale == "en" { XCTAssertTrue(app.staticTexts["Follows the usual pattern"].exists) }
            shot(app, "ac8-sleep-plan-\(locale)")
            app.buttons["sleepPlanDone"].tap()
            expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: sheet)
            waitForExpectations(timeout: 10)
            app.terminate()
        }
    }

    func testNightWakingPlanShowsTheMorningWake() {
        let app = launch("nightWaking", at: "02:20", on: "2026-11-21")
        card(app, contains: "Morning wake").tap()
        let wake = app.descendants(matching: .any)["sleepPlanWake"]
        XCTAssertTrue(wake.waitForExistence(timeout: 10), "no morning wake in the Sleep Plan")
        XCTAssertTrue(wake.label.contains("Morning wake"), wake.label)
        XCTAssertFalse(app.descendants(matching: .any)["sleepPlanNoNaps"].exists)
        shot(app, "ac8-night-waking-plan")
    }

    func testSwitchingBabyRecomputesTheLine() {
        let app = launch("twoBabies", at: "10:30")
        _ = card(app, contains: "Next nap")
        pickBaby("Rowan", in: app)
        // Rowan has no sleep logged: insufficient data hides the line.
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: app.buttons["sleepPredictionLine"])
        waitForExpectations(timeout: 10)
        pickBaby("Freja", in: app)
        _ = card(app, contains: "Next nap")
    }

    /// Waits for the menu to present its option before tapping it: a tap while the menu is still
    /// opening is dropped and leaves the menu open on the old baby.
    private func pickBaby(_ name: String, in app: XCUIApplication) {
        app.buttons["babyPicker"].tap()
        let option = app.buttons["babyOption-\(name)"]
        XCTAssertTrue(option.waitForExistence(timeout: 10), "no \(name) in the baby menu")
        option.tap()
        // Selecting is async: wait for the picker's label rather than reading it once.
        expectation(for: NSPredicate(format: "label == %@", name), evaluatedWith: app.buttons["babyPicker"])
        waitForExpectations(timeout: 10)
    }

    func testLineRecomputesWhenASleepStartsStopsAndIsDeleted() {
        let app = launch("awake", at: "10:30")
        let before = card(app, contains: "Next nap").label

        app.buttons["quickAction-sleep"].tap()
        _ = card(app, contains: "Expected wake")

        app.buttons["runningSleepRow"].tap()
        let stop = app.buttons["stopSleepButton"]
        XCTAssertTrue(stop.waitForExistence(timeout: 10))
        stop.tap()
        _ = card(app, contains: "Next nap")

        // Deleting the oldest row today (the night into it) changes what the day is anchored to.
        let rows = app.buttons.matching(identifier: "timelineRow")
        let oldest = rows.element(boundBy: rows.count - 1)
        scrollTo(oldest, in: app)
        oldest.tap()
        let deleteButton = app.buttons["deleteEventButton"]
        scrollTo(deleteButton, in: app)
        deleteButton.tap()
        app.alerts.buttons["confirmDeleteButton"].firstMatch.tap()
        let changed = NSPredicate(format: "label != %@", before)
        expectation(for: changed, evaluatedWith: app.buttons["sleepPredictionLine"])
        waitForExpectations(timeout: 10)
    }
}
