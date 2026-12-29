import XCTest

/// R4: bottle, diaper and vitamin D from the quick-action bar, editing and deleting a timeline entry,
/// and a past sleep from the Sleep button's long-press menu (SWF-68 AC1).
@MainActor
final class QuickLoggingUITests: LocalUITestCase {
    func testBottleDiaperVitaminDAndEventEditDelete() {
        // A fixed midday clock, so the past sleep's default half hour stays inside one day.
        let app = launch(
            locale: "en", mode: .seedEmptyBaby, extraArguments: ["-babytabs-now", "2026-11-20T12:40:00+01:00"])
        waitForHome(app, baby: "Freja")
        let rows = app.buttons.matching(identifier: "timelineRow")

        // A bottle with a picked time (SWF-172): the tap on its amount saves (SWF-175).
        app.buttons["quickAction-feed"].tap()
        let preset90 = app.buttons["preset-90"]
        XCTAssertTrue(preset90.waitForExistence(timeout: 10), "R4: no feed sheet")
        let time = app.buttons["logTimeRow"]
        XCTAssertTrue(time.label.contains("Now, 12:4"), "R4: the time row isn't Now: \(time.label)")
        time.tap()
        pickHour("11", in: app)
        expectation(for: NSPredicate(format: "label CONTAINS %@", "11:40"), evaluatedWith: time)
        waitForExpectations(timeout: 10)
        let hourWheel = app.pickerWheels.element(boundBy: app.pickerWheels.count - 2)
        XCTAssertEqual((hourWheel.value as? String)?.prefix(2), "11", "R4: the wheel left the picked hour")
        preset90.tap()
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 10), "R4: bottle not logged")
        XCTAssertTrue(rows.firstMatch.label.contains("11:40"), "R4: picked time lost: \(rows.firstMatch.label)")

        // Only its time changes in the edit sheet.
        rows.firstMatch.tap()
        let save = app.buttons["editSaveButton"]
        XCTAssertTrue(save.waitForExistence(timeout: 10), "R4: no edit sheet")
        XCTAssertFalse(save.isEnabled, "R4: Save is on before anything changed")
        openClock("editTimePicker", in: app)
        pickHour("10", in: app)
        dismissSheet(app)
        save.tap()
        expectation(for: NSPredicate(format: "label CONTAINS %@", "10:40"), evaluatedWith: rows.firstMatch)
        waitForExpectations(timeout: 10)

        // Edit it from the timeline: another preset and a note.
        rows.firstMatch.tap()
        let preset120 = app.buttons["preset-120"]
        XCTAssertTrue(preset120.waitForExistence(timeout: 10), "R4: no edit sheet")
        preset120.tap()
        type("Warm", into: app.textFields["noteField"])
        app.buttons["editSaveButton"].tap()
        expectation(for: NSPredicate(format: "label CONTAINS %@", "120"), evaluatedWith: rows.firstMatch)
        waitForExpectations(timeout: 10)

        // Other amount: a number and Save. Deleted again, so the counts below start from one row.
        app.buttons["quickAction-feed"].tap()
        let other = app.buttons["customAmountButton"]
        XCTAssertTrue(other.waitForExistence(timeout: 10), "R4: no Other amount")
        other.tap()
        XCTAssertFalse(app.buttons["saveButton"].isEnabled, "R4: Save is on without an amount")
        type("75", into: app.textFields["customAmountField"])
        app.buttons["saveButton"].tap()
        expectation(for: NSPredicate(format: "count == 2"), evaluatedWith: rows)
        expectation(for: NSPredicate(format: "label CONTAINS %@", "75"), evaluatedWith: rows.firstMatch)
        waitForExpectations(timeout: 10)
        deleteNewest(app, leaving: 1)

        // Solids: a note, then one tap on the size saves both (SWF-220).
        app.buttons["quickAction-feed"].tap()
        let large = app.buttons["solids-large"]
        XCTAssertTrue(large.waitForExistence(timeout: 10), "SWF-220: no solids in the feed sheet")
        type("Banana", into: app.textFields["noteField"])
        large.tap()
        expectation(for: NSPredicate(format: "count == 2"), evaluatedWith: rows)
        expectation(for: NSPredicate(format: "label CONTAINS %@", "Solids, large"), evaluatedWith: rows.firstMatch)
        waitForExpectations(timeout: 10)
        XCTAssertTrue(rows.firstMatch.label.contains("Banana"), "SWF-220: no note: \(rows.firstMatch.label)")
        rows.firstMatch.tap()
        let taste = app.buttons["solids-taste"]
        XCTAssertTrue(taste.waitForExistence(timeout: 10), "SWF-220: no sizes in the edit sheet")
        XCTAssertTrue(app.buttons["solids-large"].isSelected, "SWF-220: the logged size isn't selected")
        taste.tap()
        save.tap()
        expectation(for: NSPredicate(format: "label CONTAINS %@", "Solids, taste"), evaluatedWith: rows.firstMatch)
        waitForExpectations(timeout: 10)
        deleteNewest(app, leaving: 1)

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
        deleteNewest(app, leaving: 1)

        // Vitamin D in one tap: its status row names who gave it, the button reads "Given today".
        let vitaminDRow = app.descendants(matching: .any)["status-vitaminD"]
        XCTAssertTrue(vitaminDRow.exists, "R4: no vitamin D row")
        let vitaminD = app.buttons["quickAction-vitaminD"]
        vitaminD.tap()
        expectation(for: NSPredicate(format: "label CONTAINS %@", "Alex"), evaluatedWith: vitaminDRow)
        expectation(for: NSPredicate(format: "value == %@", "Given today"), evaluatedWith: vitaminD)
        waitForExpectations(timeout: 10)

        // AC1: long-press Sleep → Log past sleep, with a note; the default last half hour saves.
        app.buttons["quickAction-sleep"].press(forDuration: 1.0)
        let logPast = app.buttons["sleepMenu-logPast"]
        XCTAssertTrue(logPast.waitForExistence(timeout: 10), "AC1: no Sleep menu on long-press")
        logPast.tap()
        let savePast = app.buttons["savePastSleepButton"]
        XCTAssertTrue(savePast.waitForExistence(timeout: 10), "AC1: no Log past sleep sheet")
        XCTAssertTrue(
            app.descendants(matching: .any)["sleepSummary"].label.contains("30 min"), "AC1: no 30 min on top")
        type("In the pram", into: app.textFields["pastSleepNoteField"])
        savePast.tap()
        let sleepRow = app.descendants(matching: .any)["sleepStatTotal"]
        expectation(for: NSPredicate(format: "label CONTAINS %@", "30 min"), evaluatedWith: sleepRow)
        expectation(for: NSPredicate(format: "count == 2"), evaluatedWith: rows)
        waitForExpectations(timeout: 10)
        // The bottle, moved to 10:40, sorts below the sleep.
        rows.firstMatch.tap()
        let note = app.textFields["noteField"]
        XCTAssertTrue(note.waitForExistence(timeout: 10), "AC1: no edit sheet for the past sleep")
        XCTAssertEqual(note.value as? String, "In the pram", "AC1: past sleep lost its note")
    }

    private func deleteNewest(_ app: XCUIApplication, leaving count: Int) {
        let rows = app.buttons.matching(identifier: "timelineRow")
        rows.firstMatch.tap()
        let deleteButton = app.buttons["deleteEventButton"]
        scrollTo(deleteButton, in: app)
        deleteButton.tap()
        app.alerts.buttons["confirmDeleteButton"].firstMatch.tap()
        expectation(for: NSPredicate(format: "count == %d", count), evaluatedWith: rows)
        waitForExpectations(timeout: 10)
    }

    /// Taps a compact picker's time, next to its date.
    private func openClock(_ picker: String, in app: XCUIApplication) {
        app.datePickers[picker].buttons.matching(NSPredicate(format: "label MATCHES %@", "[0-9]{2}:[0-9]{2}"))
            .firstMatch.tap()
    }

    /// Turns the open time wheel's hour; 24 hours, so there is no AM/PM wheel (SWF-172 AC9).
    private func pickHour(_ hour: String, in app: XCUIApplication) {
        let wheels = app.pickerWheels
        XCTAssertTrue(wheels.firstMatch.waitForExistence(timeout: 10), "R4: no time wheels")
        // Minutes last; the log sheet's wheel starts with the day.
        wheels.element(boundBy: wheels.count - 2).adjust(toPickerWheelValue: hour)
    }
}
