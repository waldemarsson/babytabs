import XCTest

/// R7: Trends opens on Sleep, a pattern row shows its details, Breastfeeding renders, and weight rows
/// edit and delete;
/// R10: the Development screen's leap action changes the leap's status.
@MainActor
final class ChartsAndDevelopmentUITests: LocalUITestCase {
    func testWeightEditDeleteHistoryTabsAndLeapMark() {
        let app = launch(
            locale: "en", mode: .seedSample, extraArguments: ["-babytabs-now", "2026-12-09T14:30:00+01:00"])
        waitForHome(app, baby: "Freja")

        // Trends opens on Sleep, at 14 days; Breastfeeding has its own range.
        app.buttons["trendsButton"].tap()
        let pattern = app.descendants(matching: .any)["sleepPatternChart"]
        XCTAssertTrue(pattern.waitForExistence(timeout: 10), "R7: Trends didn't open on Sleep")
        XCTAssertTrue(app.buttons["range-14"].isSelected, "R7: Sleep didn't start at 14 days")
        app.buttons["range-90"].tap()
        // Under the last row, the nearest one is today, with its nap.
        pattern.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.98)).tap()
        let detail = app.staticTexts["patternDetail"]
        expectation(for: NSPredicate(format: "label CONTAINS %@", "1 nap"), evaluatedWith: detail)
        waitForExpectations(timeout: 10)
        selectTrendsTab(app, 1)
        XCTAssertTrue(
            app.descendants(matching: .any)["historyChart"].waitForExistence(timeout: 10), "R7: no breastfeeding chart")
        XCTAssertTrue(app.buttons["range-14"].isSelected, "R7: Breastfeeding shares Sleep's range")

        // Weight is last.
        selectTrendsTab(app, 2)
        let weightRows = app.buttons.matching(identifier: "weightRow")
        XCTAssertTrue(weightRows.firstMatch.waitForExistence(timeout: 10), "R7: no weight list")
        XCTAssertEqual(weightRows.count, 3)

        // The newest weight (5 200 g) → 5 350 g.
        weightRows.firstMatch.tap()
        let gramsField = app.textFields["gramsField"]
        XCTAssertTrue(gramsField.waitForExistence(timeout: 10), "R7: no edit weight sheet")
        XCTAssertEqual(gramsField.value as? String, "5200")
        clearAndType("5350", into: gramsField)
        // A tap fired while the number pad is still sliding in can miss Save under CI lag.
        let save = app.buttons["saveWeightButton"]
        expectation(for: NSPredicate(format: "isEnabled == true AND hittable == true"), evaluatedWith: save)
        // 30 s like the row check below: a slow runner timed out here at 10 s (run 48904441883).
        waitForExpectations(timeout: 30)
        save.tap()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: gramsField)
        waitForExpectations(timeout: 10)
        // 30 s: on the CI runner one query of the Charts screen took ~9 s, so a 10 s wait could
        // time out while the row already read 5 350 g (PR #99's first CI run, screen recording).
        expectation(for: NSPredicate(format: "label CONTAINS %@", "5 350 g"), evaluatedWith: weightRows.firstMatch)
        waitForExpectations(timeout: 30)

        // Delete it behind a confirmation.
        weightRows.firstMatch.tap()
        let deleteWeight = app.buttons["deleteWeightButton"]
        XCTAssertTrue(deleteWeight.waitForExistence(timeout: 10), "R7: no delete weight button")
        deleteWeight.tap()
        app.alerts.buttons["confirmDeleteWeightButton"].firstMatch.tap()
        expectation(for: NSPredicate(format: "count == 2"), evaluatedWith: weightRows)
        waitForExpectations(timeout: 10)

        goBack(app)

        // R10: Development opens on this week, with the four nearest rows until Show all.
        let devCard = app.buttons["developmentCard"]
        XCTAssertTrue(devCard.waitForExistence(timeout: 10), "R10: no development card")
        devCard.tap()
        let heading = app.staticTexts["nowSection"]
        XCTAssertTrue(heading.waitForExistence(timeout: 10), "R10: no Now")
        XCTAssertEqual(heading.label, "Now, week 10")
        let showAll = app.buttons["showAllButton"]
        scrollTo(showAll, in: app)
        showAll.tap()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: showAll)
        waitForExpectations(timeout: 10)

        // Leap 2 has passed: its row in Earlier opens the card without marking it, and closes it again.
        let row = app.descendants(matching: .any)["leapRow-2"].firstMatch
        let actionButton = app.buttons["leapAction-2"]
        scrollTo(row, in: app)
        XCTAssertTrue(row.label.contains("Passed"), "R10: leap 2 isn't in Earlier: \(row.label)")
        row.tap()
        XCTAssertTrue(actionButton.waitForExistence(timeout: 10), "R10: the row didn't open")
        // Read more and the row share a list row: opening one neither closes the other nor marks the leap.
        let readMore = app.descendants(matching: .any)["leapReadMore-2"].firstMatch
        scrollTo(readMore, in: app)
        readMore.tap()
        XCTAssertTrue(
            app.staticTexts["leapDetail-2"].waitForExistence(timeout: 10), "R10: Read more didn't open")
        XCTAssertEqual(actionButton.label, "Mark as started", "R10: opening the row marked the leap")
        scrollTo(row, in: app)
        row.tap()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: actionButton)
        waitForExpectations(timeout: 10)
        row.tap()
        XCTAssertTrue(actionButton.waitForExistence(timeout: 10), "R10: the row didn't open again")

        // The action moves it to Now, with its new state.
        scrollTo(actionButton, in: app)
        actionButton.tap()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: row)
        waitForExpectations(timeout: 10)
        let status = app.staticTexts["leapStatus-2"]
        for _ in 0..<12 where !(status.exists && status.isHittable) { app.swipeDown() }
        XCTAssertEqual(status.label, "In progress", "R10: leap 2 isn't in Now")
    }
}
