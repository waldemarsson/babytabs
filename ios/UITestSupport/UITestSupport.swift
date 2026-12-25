import XCTest

/// Base class for local-first XCUITests (zero Docker or backend dependency). Compiled into both
/// `BabyTabsUITests` (the PR smoke and the full journeys) and `BabyTabsScreenshotTests` (opt-in captures).
@MainActor
class LocalUITestCase: XCTestCase {
    enum LaunchMode {
        /// Wipes SwiftData and UserDefaults to test fresh onboarding.
        case reset
        /// Seeds caregiver "Alex", baby "Freja", yesterday events (no Vitamin D), today events, weights, and a leap mark.
        case seedSample
        /// Seeds caregiver "Alex" and baby "Freja" with zero events.
        case seedEmptyBaby
        /// Keeps existing on-disk SwiftData and UserDefaults across relaunches.
        case keepStore
    }

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func launch(
        locale: String? = "en",
        mode: LaunchMode = .seedEmptyBaby,
        sync: Bool = false,
        followsDeviceTimeZone: Bool? = false,
        liveActivity: Bool = false,
        extraArguments: [String] = []
    ) -> XCUIApplication {
        let app = XCUIApplication()
        if let locale {
            app.launchArguments += ["-babytabs-locale", locale]
        }
        // The switch persists on the simulator; pinned off so one test's choice never moves another's
        // days (SWF-71). `nil` reads the stored value, to check it survives a relaunch.
        if let followsDeviceTimeZone {
            app.launchArguments += ["-babytabs-follow-device-timezone", followsDeviceTimeZone ? "YES" : "NO"]
        }
        // Debug-only: no animations or 1 Hz re-renders, and a short Saved confirmation.
        app.launchArguments += ["-babytabs-ui-test", "-babytabs-saved-delay", "0.05"]
        // Off unless a test checks it: test simulators have no iCloud account.
        if !sync { app.launchArguments.append("-babytabs-disable-sync") }
        // Off unless a capture shows it, so running sleeps never pile Live Activities onto the Lock Screen.
        if !liveActivity { app.launchArguments.append("-babytabs-disable-live-activity") }
        switch mode {
        case .reset:
            app.launchArguments.append("-babytabs-reset-store")
        case .seedSample:
            app.launchArguments.append("-babytabs-seed-sample")
        case .seedEmptyBaby:
            app.launchArguments.append("-babytabs-seed-empty-baby")
        case .keepStore:
            break
        }
        app.launchArguments += extraArguments
        app.launch()
        return app
    }

    /// Three weeks of seeded sleep (`-babytabs-seed-sleep-history`: naps 09:00, 12:45, 16:30; night
    /// 19:30–06:30) on a fixed clock (`-babytabs-now`; November is CET, +01:00), then Today.
    func launch(sleep scenario: String, at time: String, on day: String = "2026-11-20", locale: String = "en")
        -> XCUIApplication
    {
        let app = launch(
            locale: locale, mode: .keepStore,
            extraArguments: [
                "-babytabs-now", "\(day)T\(time):00+01:00", "-babytabs-seed-sleep-history", scenario,
            ])
        waitForHome(app)
        return app
    }

    /// Today's Sleep card (SWF-78); tapping it opens the Sleep plan (or the running sleep).
    func sleepCard(_ app: XCUIApplication) -> XCUIElement {
        let card = app.descendants(matching: .any)["sleepCard"]
        XCTAssertTrue(card.waitForExistence(timeout: 10), "no Sleep card")
        return card
    }

    /// The Sleep card's window label under the track, once it contains `text`.
    @discardableResult
    func sleepWindowLabel(_ app: XCUIApplication, contains text: String) -> XCUIElement {
        let label = app.descendants(matching: .any)["sleepTrackWindowLabel"]
        XCTAssertTrue(label.waitForExistence(timeout: 10), "no Sleep card window label")
        expectation(for: NSPredicate(format: "label CONTAINS %@", text), evaluatedWith: label)
        waitForExpectations(timeout: 10)
        return label
    }

    /// CI skips these (`TEST_RUNNER_BABYTABS_SKIP_SCREENSHOTS=1`): nobody reads them there, and they
    /// make the result bundle slow to write. Failure screenshots are still taken.
    func shot(_ app: XCUIApplication, _ name: String) {
        if ProcessInfo.processInfo.environment["BABYTABS_SKIP_SCREENSHOTS"] == "1" { return }
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func type(_ text: String, into element: XCUIElement) {
        focus(element)
        element.typeText(text)
    }

    func clearAndType(_ text: String, into element: XCUIElement) {
        focus(element)
        if let current = element.value as? String, !current.isEmpty {
            let deleteString = String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count)
            element.typeText(deleteString)
        }
        element.typeText(text)
    }

    private func focus(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 10), "\(element) missing")
        element.tap()
        // CI runners sometimes drop the first tap's focus ("Neither element nor any descendant has
        // keyboard focus"): tap again when no keyboard came up.
        if !XCUIApplication().keyboards.firstMatch.waitForExistence(timeout: 3) { element.tap() }
    }

    func waitForHome(_ app: XCUIApplication, baby: String = "Freja") {
        let babyName = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier IN %@", ["homeBabyName", "babyPicker"]))
            .firstMatch
        XCTAssertTrue(babyName.waitForExistence(timeout: 15), "no home screen")
        XCTAssertEqual(babyName.label, baby)
    }

    /// Trends' pages in order: 0 Sleep, 1 Breastfeeding, 2 Weight.
    func selectTrendsTab(_ app: XCUIApplication, _ index: Int) {
        app.segmentedControls["chartsTabs"].buttons.element(boundBy: index).tap()
    }

    func openSettings(_ app: XCUIApplication) {
        let accountButton = app.buttons["accountButton"]
        XCTAssertTrue(accountButton.waitForExistence(timeout: 10))
        accountButton.tap()
        XCTAssertTrue(app.buttons["settingsAccountRow"].waitForExistence(timeout: 10), "no settings screen")
    }

    func dismissSheet(_ app: XCUIApplication) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
    }

    func goBack(_ app: XCUIApplication) {
        app.navigationBars.buttons.firstMatch.tap()
    }

    func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        var up = 0
        var down = 0
        while !(element.exists && element.isHittable), up + down < 24 {
            if up >= 12 || (element.exists && element.frame.maxY < app.frame.height * 0.3) {
                app.swipeDown()
                down += 1
            } else {
                app.swipeUp()
                up += 1
            }
        }
    }
}
