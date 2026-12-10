import XCTest

/// R11: import a backup from Settings › Household, with a count preview first, twice.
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
