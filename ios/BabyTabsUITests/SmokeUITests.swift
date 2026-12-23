import XCTest

/// The UI tests every PR runs (plan `BabyTabsCI`): only what a unit test can't show. The app launches,
/// the main screens open, one event is logged, edited and survives a relaunch, and a store that won't
/// open shows the recovery screen. At most 3 tests and 4 launches; everything else belongs in the
/// journeys (plan `BabyTabsFull`), which run on `main`.
@MainActor
final class SmokeUITests: LocalUITestCase {
    func testLoggedEventIsEditedAndSurvivesARestart() {
        let clock = ["-babytabs-now", "2026-11-20T12:40:00+01:00"]
        let app = launch(mode: .seedEmptyBaby, extraArguments: clock)
        waitForHome(app)
        app.buttons["quickAction-bottle"].tap()
        let preset90 = app.buttons["preset-90"]
        XCTAssertTrue(preset90.waitForExistence(timeout: 30), "log: no bottle sheet")
        preset90.tap()
        app.buttons["saveButton"].tap()
        let row = app.buttons["timelineRow"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30), "log: bottle not on the timeline")

        row.tap()
        let preset120 = app.buttons["preset-120"]
        XCTAssertTrue(preset120.waitForExistence(timeout: 30), "edit: no edit sheet")
        preset120.tap()
        app.buttons["editSaveButton"].tap()
        waitForLabel(of: row, toContain: "120")

        app.terminate()
        let relaunched = launch(mode: .keepStore, extraArguments: clock)
        waitForHome(relaunched)
        waitForLabel(of: relaunched.buttons["timelineRow"].firstMatch, toContain: "120")
    }

    func testMainScreensOpen() {
        let app = launch(mode: .seedSample, extraArguments: ["-babytabs-now", "2026-12-09T14:30:00+01:00"])
        waitForHome(app)

        app.buttons["trendsButton"].tap()
        XCTAssertTrue(app.buttons["weightRow"].firstMatch.waitForExistence(timeout: 30), "Trends didn't open")
        goBack(app)

        let development = app.buttons["developmentCard"]
        XCTAssertTrue(development.waitForExistence(timeout: 30), "not back on Today from Trends")
        development.tap()
        XCTAssertTrue(app.navigationBars["Development"].waitForExistence(timeout: 30), "Development didn't open")
        goBack(app)

        openSettings(app)
        goBack(app)

        sleepCard(app).tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["sleepPlanSheet"].waitForExistence(timeout: 30), "Sleep plan didn't open")
    }

    func testStoreThatWontOpenShowsRecovery() {
        // Fails the first open only, so Try again reaches Today.
        let app = launch(mode: .seedEmptyBaby, extraArguments: ["-babytabs-simulate-store-error"])
        XCTAssertTrue(
            app.staticTexts["storageRecoveryTitle"].waitForExistence(timeout: 30), "no storage recovery screen")
        app.buttons["storageRecoveryRetryButton"].tap()
        waitForHome(app)
    }

    private func waitForLabel(of element: XCUIElement, toContain text: String) {
        expectation(for: NSPredicate(format: "label CONTAINS %@", text), evaluatedWith: element)
        waitForExpectations(timeout: 30)
    }
}

/// THROWAWAY (AC5 proof): fails once, and kills the test runner once.
final class ThrowawayUITests: XCTestCase {
    private func firstTime(_ name: String) -> Bool {
        let marker = NSHomeDirectory() + "/tmp/" + name
        defer { FileManager.default.createFile(atPath: marker, contents: nil) }
        return !FileManager.default.fileExists(atPath: marker)
    }

    func testFailsOnce() { XCTAssertFalse(firstTime("throwaway-fail"), "throwaway failure") }

    func testKillsTheRunnerOnce() { if firstTime("throwaway-kill") { kill(getpid(), SIGTERM) } }

    func testRunsAfterTheRestart() {}
}
