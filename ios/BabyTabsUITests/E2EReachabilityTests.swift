import XCTest

/// Offline on Today against the local backend (I9). The simulator shares the Mac's network, so
/// offline is the Debug launch argument `-babytabs-force-offline`; the API stays reachable.
final class E2EReachabilityTests: E2ETestCase {
    // AC6
    func testOfflineShowsTheBannerAndDisablesTimers() async throws {
        let email = uniqueEmail("offline")
        let api = API(baseURL: apiURL)
        try await api.signUp(email: email, name: "Ann", test: self)
        try await api.createHousehold()
        let elsa = try await api.addBaby("Elsa")

        var app = launch(locale: "en")
        try signInToToday(app, email: email, baby: "Elsa")
        XCTAssertFalse(app.descendants(matching: .any)["offlineBanner"].exists, "offline banner while online")
        XCUIDevice.shared.press(.home)
        _ = app.wait(for: .runningBackground, timeout: 5)
        try await Task.sleep(for: .seconds(1))
        app.terminate()

        app = launch(locale: "en", keepSession: true, arguments: ["-babytabs-force-offline"])
        waitForHome(app, baby: "Elsa")
        let banner = app.descendants(matching: .any)["offlineBanner"]
        XCTAssertTrue(banner.exists, "no offline banner")
        XCTAssertEqual(banner.label, "You're offline. Reconnect to start or stop timers.")
        XCTAssertLessThan(banner.frame.maxY, app.descendants(matching: .any)["homeBabyName"].frame.minY, "banner not above the header")
        let sleepTile = app.buttons["tile-sleep"]
        XCTAssertTrue(sleepTile.waitForExistence(timeout: 10))
        XCTAssertFalse(sleepTile.isEnabled, "sleep tile starts a sleep offline")
        XCTAssertFalse(app.buttons["tile-vitaminD"].isEnabled, "vitamin D tile enabled offline")
        shot(app, "ac6-today-offline")

        // Feed: the breastfeed starts are timers too.
        app.buttons["tile-feed"].tap()
        let startLeft = app.buttons["startLeftButton"]
        XCTAssertTrue(startLeft.waitForExistence(timeout: 10))
        XCTAssertFalse(startLeft.isEnabled)
        XCTAssertFalse(app.buttons["startRightButton"].isEnabled)
        shot(app, "ac6-feed-offline")
        dismissSheet(app)
        XCTAssertTrue(sleepTile.waitForExistence(timeout: 10))

        // A running sleep keeps its card enabled (opening the drawer is allowed), while the
        // running sleep drawer's own controls are disabled offline.
        _ = try await api.startSleep(babyId: elsa)
        pullToRefresh(app)
        let runningRow = app.buttons["runningSleepRow"]
        XCTAssertTrue(runningRow.waitForExistence(timeout: 15), "no running sleep row after pull")
        XCTAssertTrue(sleepTile.isEnabled, "sleep card disabled while sleep is running offline")
        sleepTile.tap()
        let stop = app.buttons["stopSleepButton"]
        XCTAssertTrue(stop.waitForExistence(timeout: 10))
        XCTAssertFalse(stop.isEnabled)
        XCTAssertFalse(app.buttons["changeStartButton"].isEnabled)
        shot(app, "ac6-sleep-offline")
    }
}
