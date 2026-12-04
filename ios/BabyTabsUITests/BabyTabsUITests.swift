//
//  BabyTabsUITests.swift
//  BabyTabsUITests
//

import XCTest

/// Launch flows that need no backend (CI has none): the unreachable path is forced with
/// `BABYTABS_API_URL=http://localhost:1`. The flows against a real backend are in `E2ETests`.
@MainActor
final class BabyTabsUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testUnreachableAtLaunchOffersTryAgain() {
        let app = XCUIApplication()
        app.launchEnvironment["BABYTABS_API_URL"] = "http://localhost:1"
        app.launchArguments += ["-babytabs-locale", "en"]
        app.launch()

        let message = app.staticTexts["unreachableMessage"]
        XCTAssertTrue(message.waitForExistence(timeout: 20))
        XCTAssertEqual(message.label, "Can't reach BabyTabs")
        let retry = app.buttons["retryButton"]
        XCTAssertEqual(retry.label, "Try again")

        // Try again re-runs the launch check and lands on the same screen.
        retry.tap()
        XCTAssertTrue(app.buttons["retryButton"].waitForExistence(timeout: 20))

        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "unreachable"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
