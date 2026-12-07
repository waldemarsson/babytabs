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

        // Generous but bounded: a refused connection fails at once, but a host that drops it makes
        // the client wait out its 15 s request timeout, and CI simulators are slow.
        let message = app.staticTexts["unreachableMessage"]
        XCTAssertTrue(message.waitForExistence(timeout: 60), "no unreachable screen after launch")
        XCTAssertEqual(message.label, "Can't reach BabyTabs")
        let body = app.staticTexts["unreachableBody"]
        XCTAssertEqual(body.label, "BabyTabs runs on your home network. If you're away from home, check that your VPN is connected.")
        XCTAssertFalse(app.descendants(matching: .any)["offlineBanner"].exists, "offline banner while online")
        let retry = app.buttons["retryButton"]
        XCTAssertEqual(retry.label, "Try again")

        // Try again probes first: the probe fails, so the screen stays as it was (no launch spinner).
        retry.tap()
        XCTAssertTrue(message.exists, "unreachable screen left on Try again")
        XCTAssertTrue(retry.waitForExistence(timeout: 30))
        let ready = NSPredicate(format: "isEnabled == true")
        expectation(for: ready, evaluatedWith: retry)
        waitForExpectations(timeout: 30)
        XCTAssertEqual(message.label, "Can't reach BabyTabs")
        XCTAssertTrue(body.exists)

        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "ac1-unreachable"
        shot.lifetime = .keepAlways
        add(shot)
    }

    // AC7: offline at launch shows the unreachable screen with the offline banner above it.
    func testOfflineAtLaunchShowsTheBanner() {
        let app = XCUIApplication()
        app.launchEnvironment["BABYTABS_API_URL"] = "http://localhost:1"
        app.launchArguments += ["-babytabs-locale", "en", "-babytabs-force-offline"]
        app.launch()

        let message = app.staticTexts["unreachableMessage"]
        XCTAssertTrue(message.waitForExistence(timeout: 60), "no unreachable screen after launch")
        let banner = app.descendants(matching: .any)["offlineBanner"]
        XCTAssertTrue(banner.exists, "no offline banner")
        XCTAssertEqual(banner.label, "You're offline. Reconnect to start or stop timers.")
        XCTAssertLessThan(banner.frame.maxY, message.frame.minY, "banner not above the message")

        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "ac7-offline-at-launch"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
