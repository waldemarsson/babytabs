import XCTest

/// The storage recovery screen (SWF-64), forced by the Debug-only `-babytabs-simulate-store-error`:
/// English with a retry that keeps failing, Swedish recovering into Today, and Swedish at the largest
/// non-accessibility text size.
@MainActor
final class StorageRecoveryScreenshots: LocalUITestCase {
    private let failOnce = ["-babytabs-simulate-store-error"]
    private let failAlways = ["-babytabs-simulate-store-error", "always"]

    private func waitForRecovery(_ app: XCUIApplication, step: String) {
        XCTAssertTrue(
            app.staticTexts["storageRecoveryTitle"].waitForExistence(timeout: 10), "\(step): no recovery screen")
        XCTAssertEqual(
            app.staticTexts["storageRecoveryErrorCode"].label, "com.narvallabs.babytabs.storage (1)",
            "\(step): wrong error code")
        XCTAssertTrue(app.buttons["storageRecoveryRetryButton"].isHittable, "\(step): Try again not reachable")
    }

    func testRecoveryScreenAndRetry() {
        let en = launch(locale: "en", extraArguments: failAlways)
        waitForRecovery(en, step: "en")
        XCTAssertEqual(en.staticTexts["storageRecoveryTitle"].label, "Couldn’t open local storage")
        shot(en, "ac5-en")
        en.buttons["storageRecoveryRetryButton"].tap()
        XCTAssertTrue(
            en.staticTexts["storageRecoveryRetryFailed"].waitForExistence(timeout: 10), "en: failed retry not shown")
        shot(en, "ac2-en-retry-failed")
        en.terminate()

        let sv = launch(locale: "sv", extraArguments: failOnce)
        waitForRecovery(sv, step: "sv")
        XCTAssertEqual(sv.staticTexts["storageRecoveryTitle"].label, "Kunde inte öppna lokal lagring")
        shot(sv, "ac5-sv")
        sv.buttons["storageRecoveryRetryButton"].tap()
        waitForHome(sv)
        shot(sv, "ac2-sv-recovered-today")
        sv.terminate()

        let large = launch(
            locale: "sv",
            extraArguments: [
                "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL",
            ] + failOnce)
        waitForRecovery(large, step: "sv-xxxlarge")
        shot(large, "ac5-sv-xxxlarge")
    }
}
