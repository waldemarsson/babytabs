import XCTest

/// SWF-75: rendered previews of all 5 `SleepStatusWidget` families + StandBy (`en` and `sv`), plus
/// real SpringBoard Home Screen widgets (`systemSmall` & `systemMedium`, Awake & Asleep) and a live
/// interactive Start / Stop sleep tap verified back in Today.
@MainActor
final class WidgetScreenshots: LocalUITestCase {
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    /// Captures the production `SleepStatusWidgetView` across all 5 families, StandBy vibrant mode,
    /// and calm edge states (`Past typical window`, `No sleep logged since`) in English and Swedish.
    func testAllWidgetFamiliesAndStandByPreviews() {
        for locale in ["en", "sv"] {
            let app = launch(
                locale: locale,
                mode: .keepStore,
                extraArguments: ["-babytabs-preview-widgets"]
            )
            XCTAssertTrue(
                app.descendants(matching: .any)["widgetPreviewGallery"].waitForExistence(timeout: 15),
                "\(locale): widget preview gallery did not appear"
            )
            shot(app, "ac5-families-\(locale)")
            app.scrollViews.firstMatch.swipeUp()
            XCTAssertTrue(
                app.descendants(matching: .any)["widgetEdgeRow"].waitForExistence(timeout: 5),
                "\(locale): edge row missing"
            )
            shot(app, "ac5-edges-\(locale)")
            app.terminate()
        }
    }

    /// Adds the real `SleepStatusWidget` to the Simulator Home Screen and exercises its interactive
    /// Start / Stop sleep button, verifying Today reflects the widget write immediately.
    func testHomeScreenWidgetInteractiveToggle() {
        let app = launch(
            locale: "en",
            mode: .keepStore,
            extraArguments: ["-babytabs-seed-sleep-history", "awakeRecent"]
        )
        waitForHome(app)
        let header = app.descendants(matching: .any)["sleepCardHeader"]
        XCTAssertTrue(header.waitForExistence(timeout: 10), "no Sleep card on Today")
        XCTAssertTrue(header.label.contains("Awake"), "expected Awake seed before widget tap")

        // Go to Home Screen and open the widget gallery if the widget isn't already placed.
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(springboard.wait(for: .runningForeground, timeout: 10))
        if !widgetButton(containing: "Start sleep").waitForExistence(timeout: 4)
            && !widgetButton(containing: "Stop sleep").exists
        {
            addBabyTabsWidget(medium: true)
        }
        let startBtn = widgetButton(containing: "Start sleep")
        XCTAssertTrue(startBtn.waitForExistence(timeout: 15), "Home Screen widget Start sleep button not found")
        shot(springboard, "ac2-widget-home-awake-en")

        // Tap Start sleep directly on the real Home Screen widget.
        startBtn.tap()
        let stopBtn = widgetButton(containing: "Stop sleep")
        XCTAssertTrue(stopBtn.waitForExistence(timeout: 15), "Home Screen widget did not switch to Stop sleep")
        shot(springboard, "ac2-widget-home-asleep-en")

        // Reopen BabyTabs and confirm Today reconciled the widget write via Darwin notification / active.
        app.activate()
        XCTAssertTrue(header.waitForExistence(timeout: 10))
        expectation(for: NSPredicate(format: "label CONTAINS %@", "Asleep"), evaluatedWith: header)
        waitForExpectations(timeout: 15)
        shot(app, "ac2-today-after-widget-start")

        // Return Home and tap Stop sleep on the widget.
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(stopBtn.waitForExistence(timeout: 10))
        stopBtn.tap()
        XCTAssertTrue(startBtn.waitForExistence(timeout: 15), "Home Screen widget did not switch back to Start sleep")
        shot(springboard, "ac2-widget-home-after-stop")

        app.activate()
        XCTAssertTrue(header.waitForExistence(timeout: 10))
        expectation(for: NSPredicate(format: "label CONTAINS %@", "Awake"), evaluatedWith: header)
        waitForExpectations(timeout: 15)
        shot(app, "ac2-today-after-widget-stop")

        // Clean up by switching locale to sv and reloading the same placed widget.
        let svApp = launch(locale: "sv", mode: .keepStore)
        waitForHome(svApp)
        XCUIDevice.shared.press(.home)
        let svStart = widgetButton(containing: "Starta sömn")
        if svStart.waitForExistence(timeout: 15) {
            shot(springboard, "ac5-widget-home-awake-sv")
        }
        svApp.terminate()
    }

    /// SWF-169 AC3/AC6: the widget's Stop with the app not running removes the Lock Screen card without
    /// opening the app; a tap beside the button opens the app, on the running sleep if there is one.
    func testWidgetStopWithTheAppNotRunning() {
        let app = launch(
            locale: "en", mode: .keepStore, liveActivity: true,
            extraArguments: ["-babytabs-seed-sleep-history", "asleepRecent"])
        waitForHome(app)
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(springboard.wait(for: .runningForeground, timeout: 10))
        let stop = widgetButton(containing: "Stop sleep")
        let start = widgetButton(containing: "Start sleep")
        if !stop.waitForExistence(timeout: 4), !start.exists { addBabyTabsWidget(medium: true) }
        XCTAssertTrue(stop.waitForExistence(timeout: 15), "no Stop sleep on the widget")
        XCTAssertTrue(lockScreenShowsCard(), "no Live Activity to begin with")
        shot(springboard, "swf169-widget-before-lockscreen")
        XCUIDevice.shared.press(.home)

        // Beside the button, asleep: the running sleep.
        tapWidgetBeside(stop)
        let drawer = app.descendants(matching: .any)["runningDrawer"]
        XCTAssertTrue(drawer.waitForExistence(timeout: 15), "the widget's tap opened no drawer")
        shot(app, "swf169-widget-tap-asleep")

        XCUIDevice.shared.press(.home)
        app.terminate()
        XCTAssertTrue(stop.waitForExistence(timeout: 10))
        stop.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 15), "the widget did not switch to Start sleep")
        XCTAssertNotEqual(app.state, .runningForeground, "Stop opened the app")
        sleep(1)  // the widget cross-fades
        shot(springboard, "swf169-widget-after-stop")
        XCTAssertFalse(lockScreenShowsCard(), "the card is still on the Lock Screen")
        shot(springboard, "swf169-widget-after-stop-lockscreen")
        XCUIDevice.shared.press(.home)

        // Beside the button, awake: plain Today.
        tapWidgetBeside(start)
        waitForHome(app)
        let header = app.descendants(matching: .any)["sleepCardHeader"]
        XCTAssertTrue(header.waitForExistence(timeout: 10), "no Sleep card")
        XCTAssertTrue(header.label.contains("Awake"), "still asleep: \(header.label)")
        XCTAssertFalse(drawer.exists, "a drawer with no sleep running")
        shot(app, "swf169-widget-tap-awake")
    }

    /// Pulls the cover sheet down; its clock says it has settled.
    private func lockScreenShowsCard() -> Bool {
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.005)).press(
            forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.7)))
        sleep(3)
        return springboard.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Freja is sleeping")).firstMatch.exists
    }

    /// The medium widget's text, left of its button.
    private func tapWidgetBeside(_ button: XCUIElement) {
        button.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: -90, dy: 0)).tap()
    }

    private func widgetButton(containing text: String) -> XCUIElement {
        springboard.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func addBabyTabsWidget(medium: Bool) {
        // Enter Home Screen jiggle mode via long press on empty area near bottom of icon grid.
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72)).press(forDuration: 1.5)
        let editBtn = springboard.buttons["Edit"].firstMatch
        if editBtn.waitForExistence(timeout: 5) {
            editBtn.tap()
            let addWidget = springboard.buttons["Add Widget"].firstMatch
            if addWidget.waitForExistence(timeout: 5) { addWidget.tap() }
        } else {
            let plus = springboard.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Add")).firstMatch
            if plus.waitForExistence(timeout: 5) { plus.tap() }
        }

        let search = springboard.searchFields.firstMatch
        if search.waitForExistence(timeout: 8) {
            search.tap()
            search.typeText("BabyTabs")
        }
        let cell = springboard.cells.matching(NSPredicate(format: "label CONTAINS[c] %@", "BabyTabs")).firstMatch
        if !cell.waitForExistence(timeout: 8) {
            let staticText = springboard.staticTexts["BabyTabs"].firstMatch
            XCTAssertTrue(staticText.waitForExistence(timeout: 8), "BabyTabs not found in widget gallery")
            staticText.tap()
        } else {
            cell.tap()
        }

        if medium {
            let collection = springboard.collectionViews.firstMatch
            if collection.waitForExistence(timeout: 5) {
                collection.swipeLeft()
            }
        }

        let add = springboard.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Add Widget")).firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 8), "Add Widget button missing")
        add.tap()
        let done = springboard.buttons["Done"].firstMatch
        if done.waitForExistence(timeout: 5) { done.tap() } else { XCUIDevice.shared.press(.home) }
    }
}
