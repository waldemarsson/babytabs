import XCTest

/// R4: bottle, diaper and vitamin D from the quick-action bar, and editing and deleting a timeline entry.
@MainActor
final class QuickLoggingUITests: LocalUITestCase {
    func testBottleDiaperVitaminDAndEventEditDelete() {
        let app = launch(locale: "en", mode: .seedEmptyBaby)
        waitForHome(app, baby: "Freja")
        let rows = app.buttons.matching(identifier: "timelineRow")

        // Bottle preset, saved.
        app.buttons["quickAction-bottle"].tap()
        let preset90 = app.buttons["preset-90"]
        XCTAssertTrue(preset90.waitForExistence(timeout: 10), "R4: no bottle sheet")
        preset90.tap()
        app.buttons["saveButton"].tap()
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 10), "R4: bottle not logged")

        // Edit it from the timeline: another preset and a note.
        rows.firstMatch.tap()
        let preset120 = app.buttons["preset-120"]
        XCTAssertTrue(preset120.waitForExistence(timeout: 10), "R4: no edit sheet")
        preset120.tap()
        type("Warm", into: app.textFields["noteField"])
        app.buttons["editSaveButton"].tap()
        expectation(for: NSPredicate(format: "label CONTAINS %@", "120"), evaluatedWith: rows.firstMatch)
        waitForExpectations(timeout: 10)

        // A diaper option logs at once and closes the sheet.
        app.buttons["quickAction-diaper"].tap()
        let peeSmall = app.buttons["diaper-pee-small"]
        XCTAssertTrue(peeSmall.waitForExistence(timeout: 10), "R4: no diaper sheet")
        peeSmall.tap()
        expectation(
            for: NSPredicate(format: "exists == false"), evaluatedWith: app.descendants(matching: .any)["logSheet"])
        waitForExpectations(timeout: 10)
        expectation(for: NSPredicate(format: "count == 2"), evaluatedWith: rows)
        waitForExpectations(timeout: 10)

        // Delete the newest (the diaper) behind a confirmation.
        rows.firstMatch.tap()
        let deleteButton = app.buttons["deleteEventButton"]
        scrollTo(deleteButton, in: app)
        deleteButton.tap()
        app.alerts.buttons["confirmDeleteButton"].firstMatch.tap()
        expectation(for: NSPredicate(format: "count == 1"), evaluatedWith: rows)
        waitForExpectations(timeout: 10)

        // Vitamin D in one tap: its status row names who gave it, the button reads "Given today".
        let vitaminDRow = app.descendants(matching: .any)["status-vitaminD"]
        XCTAssertTrue(vitaminDRow.exists, "R4: no vitamin D row")
        let vitaminD = app.buttons["quickAction-vitaminD"]
        vitaminD.tap()
        expectation(for: NSPredicate(format: "label CONTAINS %@", "Alex"), evaluatedWith: vitaminDRow)
        expectation(for: NSPredicate(format: "value == %@", "Given today"), evaluatedWith: vitaminD)
        waitForExpectations(timeout: 10)
    }
}
