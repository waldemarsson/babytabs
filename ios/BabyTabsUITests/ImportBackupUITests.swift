import XCTest

/// AC4: Import backup from onboarding and Settings → Household, with a count preview first.
@MainActor
final class ImportBackupUITests: LocalUITestCase {
    /// The fixture `scripts/export-nas-sqlite.py` generated; the Debug-only `-babytabs-import-file`
    /// argument stands in for the system file picker, which UI tests can't drive.
    private var importArguments: [String] {
        let fixture = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "BabyTabsTests/Fixtures/sample-backup.json")
        return ["-babytabs-import-file", fixture.path]
    }

    /// Waits for the preview (decoded off the main actor) to show its first row.
    private func value(_ app: XCUIApplication, _ id: String) -> String {
        let row = app.descendants(matching: .any)[id]
        XCTAssertTrue(row.waitForExistence(timeout: 10), "\(id) missing")
        return row.label
    }

    /// A row of a preview already on screen: rendered together with the first, so no wait.
    private func shown(_ app: XCUIApplication, _ id: String) -> String {
        let row = app.descendants(matching: .any)[id]
        XCTAssertTrue(row.exists, "\(id) missing")
        return row.label
    }

    func testImportFromOnboardingShowsPreviewThenTodayAndCharts() {
        let app = launch(locale: "en", mode: .reset, extraArguments: importArguments)
        type("Alex", into: app.textFields["nameField"])
        app.buttons["continueButton"].tap()

        let importButton = app.buttons["importBackupButton"]
        XCTAssertTrue(importButton.waitForExistence(timeout: 15), "no add baby screen")
        shot(app, "ac4-step1-onboarding")
        importButton.tap()

        XCTAssertTrue(value(app, "importPreviewBabies").contains("Juniper and Rowan"))
        XCTAssertTrue(shown(app, "importPreviewDates").contains("2026-12-01 – 2026-12-07"))
        XCTAssertTrue(shown(app, "importPreviewSleeps").hasSuffix("14"))
        XCTAssertTrue(shown(app, "importPreviewBreastfeeds").hasSuffix("7"))
        XCTAssertTrue(shown(app, "importPreviewBottles").hasSuffix("8"))
        XCTAssertTrue(shown(app, "importPreviewDiapers").hasSuffix("16"))
        XCTAssertTrue(shown(app, "importPreviewVitaminD").hasSuffix("7"))
        XCTAssertTrue(shown(app, "importPreviewWeights").hasSuffix("3"))
        XCTAssertTrue(shown(app, "importPreviewLeapMarks").hasSuffix("2"))
        XCTAssertTrue(shown(app, "importPreviewNew").hasSuffix("59"))
        shot(app, "ac4-step2-preview")

        app.buttons["confirmImportButton"].tap()
        // Today opens on the newest baby, like after adding one.
        waitForHome(app, baby: "Rowan")
        // Relaunch on Juniper, who holds the week of history (the menu picker is flaky to drive).
        app.terminate()
        let relaunched = launch(locale: "en", mode: .keepStore, extraArguments: ["-babytabs-selected-baby", "6f1d2c3b-0000-4000-8000-0000000000b1"])
        waitForHome(relaunched, baby: "Juniper")
        shot(relaunched, "ac4-step3-today")

        relaunched.buttons["trendsButton"].tap()
        let weightRows = relaunched.buttons.matching(identifier: "weightRow")
        XCTAssertTrue(weightRows.firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(weightRows.count, 3)
        relaunched.segmentedControls["chartsTabs"].buttons.element(boundBy: 1).tap()
        XCTAssertTrue(relaunched.descendants(matching: .any)["historyChart"].waitForExistence(timeout: 10))
        shot(relaunched, "ac4-step4-charts-sleep")
    }

    func testImportFromSettingsHouseholdIsIdempotent() {
        let app = launch(locale: "en", mode: .seedEmptyBaby, extraArguments: importArguments)
        waitForHome(app, baby: "Freja")
        openSettings(app)
        app.buttons["settingsHouseholdRow"].tap()

        XCTAssertTrue(app.switches["trackSleepToggle"].waitForExistence(timeout: 10))
        let importButton = app.buttons["importBackupButton"]
        scrollTo(importButton, in: app)
        importButton.tap()
        XCTAssertTrue(value(app, "importPreviewNew").hasSuffix("59"))
        app.buttons["confirmImportButton"].tap()
        let done = app.staticTexts["importBackupDone"]
        XCTAssertTrue(done.waitForExistence(timeout: 10))
        XCTAssertEqual(done.label, "Records imported: 59")
        shot(app, "ac4-step5-settings-imported")

        // The same file again: everything is already here, nothing is added.
        importButton.tap()
        XCTAssertTrue(value(app, "importPreviewAlreadyHere").hasSuffix("59"))
        XCTAssertTrue(shown(app, "importPreviewNew").hasSuffix("0"))
        XCTAssertTrue(app.staticTexts["importPreviewExisting"].exists)
        shot(app, "ac4-step6-reimport-preview")
        app.buttons["confirmImportButton"].tap()
        XCTAssertTrue(done.waitForExistence(timeout: 10))
        XCTAssertEqual(done.label, "Records imported: 0")
    }
}
