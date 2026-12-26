import XCTest

/// R11: import a backup from Settings home, with a count preview first, twice.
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

    func testImportFromSettingsIsIdempotent() {
        let app = launch(locale: "en", mode: .seedEmptyBaby, extraArguments: importArguments)
        waitForHome(app, baby: "Freja")
        openSettings(app)

        let importButton = app.buttons["importBackupButton"]
        scrollTo(importButton, in: app)
        importButton.tap()
        XCTAssertTrue(value(app, "importPreviewNew").hasSuffix("59"))
        app.buttons["confirmImportButton"].tap()
        let done = app.staticTexts["importBackupDone"]
        waitUntilVisible(done)
        XCTAssertEqual(done.label, "Records imported: 59")
        shot(app, "ac4-step5-settings-imported")

        // Its row leaves the screen, and with it the hierarchy, but the result stays.
        while done.exists, !app.buttons["babyCard-Freja"].isHittable { app.swipeDown() }
        scrollTo(done, in: app)
        XCTAssertTrue(done.exists, "the result was lost when its row left the screen")

        // The same file again: everything is already here, nothing is added.
        importButton.tap()
        XCTAssertTrue(value(app, "importPreviewAlreadyHere").hasSuffix("59"))
        XCTAssertTrue(shown(app, "importPreviewNew").hasSuffix("0"))
        XCTAssertTrue(app.staticTexts["importPreviewExisting"].exists)
        shot(app, "ac4-step6-reimport-preview")
        app.buttons["confirmImportButton"].tap()
        waitUntilVisible(done)
        XCTAssertEqual(done.label, "Records imported: 0")
    }

    /// Without scrolling: the page has to bring the result into view itself.
    private func waitUntilVisible(_ result: XCUIElement) {
        expectation(for: NSPredicate(format: "exists == true AND isHittable == true"), evaluatedWith: result)
        waitForExpectations(timeout: 10)
    }
}
