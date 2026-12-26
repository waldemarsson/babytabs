import XCTest

/// R5/R6: the Sleep card above the status list (SWF-78), the Sleep plan it opens, and its columns following a sleep started, marked night (SWF-71) and stopped from the
/// quick-action bar; the plan's day strip and nap count (SWF-72); the sleep drawer's Sounds row, the Sounds
/// sheet, Room's Sounds and stop-with-sleep (SWF-74); then the baby monitor (SWF-156).
@MainActor
final class SleepPredictionUITests: LocalUITestCase {
    func testLineOpensTheSleepPlanAndFollowsASleep() {
        let app = launch(sleep: "awake", at: "10:30")
        sleepColumns(app, contain: "Next nap")
        let line = sleepCard(app)
        let list = app.descendants(matching: .any)["statusList"]
        XCTAssertTrue(list.waitForExistence(timeout: 10), "R5: no status list")
        XCTAssertLessThanOrEqual(line.frame.maxY, list.frame.minY, "R5: card \(line.frame) list \(list.frame)")
        let development = app.descendants(matching: .any)["developmentCard"]
        XCTAssertTrue(development.waitForExistence(timeout: 10), "C2: no Development line")
        let timeline = app.descendants(matching: .any)["timeline"]
        XCTAssertGreaterThanOrEqual(
            development.frame.minY, timeline.frame.maxY, "C2: Development isn't below the timeline")
        XCTAssertFalse(app.descendants(matching: .any)["status-sleep"].exists, "C1: Today still has a Sleep row")

        // SWF-188: no bar on the card; a tap between its columns and its figures, where the bar was, opens the plan.
        let sheet = app.descendants(matching: .any)["sleepPlanSheet"]
        XCTAssertFalse(app.descendants(matching: .any)["sleepTrack"].exists, "AC1: the card still has its bar")
        let header = app.descendants(matching: .any)["sleepCardHeader"].frame
        let stats = app.descendants(matching: .any)["sleepCardStats"].frame
        line.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: line.frame.width / 2, dy: (header.maxY + stats.minY) / 2 - line.frame.minY))
            .tap()
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "R6: no Sleep plan")
        for id in ["sleepPlanNap-0", "sleepPlanNap-1", "sleepPlanBedtime"] {
            XCTAssertTrue(app.descendants(matching: .any)[id].exists, "R6: Sleep plan has no \(id)")
        }
        // SWF-180: the morning nap is the day's first; the reasons are a page away, and back.
        let nap = app.descendants(matching: .any)["sleepPlanNap-0"]
        XCTAssertTrue(nap.label.hasPrefix("Nap 2"), "P2: the next nap reads \(nap.label)")
        let why = app.buttons["sleepPlanWhy"]
        scrollTo(why, in: app)
        why.tap()
        XCTAssertTrue(app.staticTexts["sleepPlanReason"].waitForExistence(timeout: 10), "P2: no page on why")
        for id in ["sleepPlanConfidence", "sleepPlanSampleDays", "sleepPlanAccuracy"] {
            XCTAssertTrue(app.descendants(matching: .any)[id].exists, "P2: the page has no \(id)")
        }
        goBack(app)
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "P2: no way back to the plan")
        // SWF-72: the day strip, and a nap count that survives closing and reopening the plan.
        XCTAssertTrue(app.descendants(matching: .any)["sleepPlanDayStrip"].exists, "P1: no day strip")
        var naps = app.segmentedControls["sleepPlanNapCount"]
        scrollTo(naps, in: app)
        naps.buttons["3"].tap()
        XCTAssertTrue(naps.buttons["3"].isSelected, "P1: 3 naps not selected")
        let done = app.buttons["sleepPlanDone"]
        scrollTo(done, in: app)
        done.tap()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: sheet)
        waitForExpectations(timeout: 10)
        line.tap()
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "P1: Sleep plan didn't reopen")
        XCTAssertTrue(app.descendants(matching: .any)["sleepPlanDayStrip"].exists, "P1: no day strip on reopen")
        naps = app.segmentedControls["sleepPlanNapCount"]
        scrollTo(naps, in: app)
        XCTAssertTrue(naps.buttons["3"].isSelected, "P1: 3 naps not kept")
        scrollTo(done, in: app)
        done.tap()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: sheet)
        waitForExpectations(timeout: 10)

        app.buttons["quickAction-sleep"].tap()
        let wake = sleepColumns(app, contain: "Usually wakes")
        let napWake = wake.label
        app.buttons["runningSleepRow"].tap()
        let stop = app.buttons["stopSleepButton"]
        XCTAssertTrue(stop.waitForExistence(timeout: 10), "R6: no sleep drawer")
        // SWF-71: the Night sleep switch shows the nap, and a flip saves at once and moves the line.
        let night = app.switches["nightSleepToggle"]
        XCTAssertTrue(night.waitForExistence(timeout: 10), "N1: no Night sleep switch")
        XCTAssertEqual(night.value as? String, "0", "N1: a 10:30 sleep isn't shown as a nap")
        night.switches.firstMatch.tap()
        expectation(for: NSPredicate(format: "value == '1'"), evaluatedWith: night)
        waitForExpectations(timeout: 10)
        expectation(for: NSPredicate(format: "label != %@", napWake), evaluatedWith: wake)
        waitForExpectations(timeout: 10)

        // SWF-74: the Sounds row above Stop plays in place and opens Room.
        let soundsRow = app.buttons["soundsRow"]
        XCTAssertTrue(soundsRow.waitForExistence(timeout: 10), "S1: no Sounds row in the sleep drawer")
        XCTAssertLessThanOrEqual(soundsRow.frame.maxY, stop.frame.minY, "S1: Sounds row isn't above Stop sleep")
        XCTAssertTrue(app.buttons["monitorRow"].exists, "M1: no monitor row next to Sounds")
        let rowPlay = app.buttons["soundsRowPlayButton"]
        rowPlay.tap()
        expectation(for: NSPredicate(format: "value == 'Playing'"), evaluatedWith: rowPlay)
        waitForExpectations(timeout: 10)
        soundsRow.tap()
        let sounds = app.descendants(matching: .any)["roomSheet"]
        XCTAssertTrue(sounds.waitForExistence(timeout: 10), "S2: the row didn't open Room")
        for id in [
            "soundType", "soundTimer", "soundVolume", "stopWithSleepToggle",
            "soundPlayButton", "soundRoutePicker", "soundSafetyNote",
        ] {
            XCTAssertTrue(app.descendants(matching: .any)[id].exists, "S2: Sounds has no \(id)")
        }
        let types = app.segmentedControls["soundType"]
        XCTAssertTrue(types.buttons["Brown"].isSelected, "S2: Brown isn't the default")
        types.buttons["Pink"].tap()
        app.segmentedControls["soundTimer"].buttons["No timer"].tap()
        let status = app.staticTexts["soundPlayStatus"]
        expectation(for: NSPredicate(format: "label == 'Pink noise, until you stop it'"), evaluatedWith: status)
        waitForExpectations(timeout: 10)
        dismissSheet(app)
        let room = app.buttons["roomButton"]
        XCTAssertTrue(room.waitForExistence(timeout: 10), "S3: no Room button on Today")
        XCTAssertEqual(room.value as? String, "Pink noise, until you stop it", "S3: Room doesn't show the sound")

        // Stopping the sleep stops the sound ("Stop when sleep stops" is on by default).
        app.buttons["runningSleepRow"].tap()
        XCTAssertTrue(stop.waitForExistence(timeout: 10), "S4: no sleep drawer")
        stop.tap()
        sleepColumns(app, contain: "Next nap")
        expectation(for: NSPredicate(format: "value == ''"), evaluatedWith: room)
        waitForExpectations(timeout: 10)
        babyMonitor(app)
    }

    /// SWF-156, SWF-175: Room's two ways to use this iPhone, both iPhones' screens and Today's strip. The other
    /// iPhone is `DemoMonitorNetwork`, a quiet room at 84%.
    private func babyMonitor(_ app: XCUIApplication) {
        let banner = app.buttons["monitorBanner"]
        let room = app.buttons["roomButton"]
        let listen = app.buttons["listenToBaby"]
        let leave = app.buttons["leaveWithBaby"]
        let back = app.buttons["monitorBack"]
        XCTAssertFalse(banner.exists, "M1: a banner with nothing running")
        room.tap()
        XCTAssertTrue(listen.waitForExistence(timeout: 10), "M1: Room has no Listen to Freja")
        leave.tap()
        XCTAssertTrue(app.staticTexts["monitorSafetyNote"].waitForExistence(timeout: 10), "M1: no start screen")
        back.tap()
        XCTAssertTrue(listen.waitForExistence(timeout: 10), "M1: no way back from the start screen")
        listen.tap()
        let station = app.buttons["listenToStation"]
        XCTAssertTrue(station.waitForExistence(timeout: 10), "M2: no station to listen to")
        back.tap()
        XCTAssertTrue(leave.waitForExistence(timeout: 10), "M2: no way back from the search")
        listen.tap()
        XCTAssertTrue(station.waitForExistence(timeout: 10), "M2: no station the second time")
        XCTAssertTrue(station.label.contains("Ready, 84% battery"), "M2: \(station.label)")
        station.tap()
        let state = app.staticTexts["monitorState"]
        XCTAssertTrue(state.waitForExistence(timeout: 10), "M3: one tap didn't connect")
        expectation(for: NSPredicate(format: "label == 'Quiet right now'"), evaluatedWith: state)
        waitForExpectations(timeout: 10)
        app.buttons["muteAlertsButton"].tap()
        XCTAssertTrue(app.buttons["muteAlertsButton"].isSelected, "M3: mute did nothing")
        dismissSheet(app)
        XCTAssertTrue(banner.waitForExistence(timeout: 10), "M4: no banner while monitoring")
        XCTAssertTrue(banner.label.contains("Quiet, muted, 84% battery in the room"), "M4: \(banner.label)")
        banner.tap()
        let stop = app.buttons["stopMonitoring"]
        XCTAssertTrue(stop.waitForExistence(timeout: 10), "M4: the banner didn't open the monitor")
        dismissSheet(app)

        // Room has one monitor row meanwhile; stopping there comes back to Room.
        room.tap()
        let row = app.buttons["monitorRow"]
        XCTAssertTrue(row.waitForExistence(timeout: 10), "M4: Room has no row for the running monitor")
        XCTAssertFalse(listen.exists, "M4: Room offers to listen twice")
        row.tap()
        XCTAssertTrue(stop.waitForExistence(timeout: 10), "M4: the row didn't open the monitor")
        stop.tap()

        XCTAssertTrue(leave.waitForExistence(timeout: 10), "M5: stopping didn't come back to Room")
        leave.tap()
        XCTAssertTrue(app.staticTexts["monitorSafetyNote"].waitForExistence(timeout: 10), "M5: no start screen")
        app.buttons["startBabyStation"].tap()
        let stopStation = app.buttons["stopBabyStation"]
        XCTAssertTrue(stopStation.waitForExistence(timeout: 10), "M5: no baby station screen")
        app.buttons["closeBabyStation"].tap()
        XCTAssertTrue(banner.waitForExistence(timeout: 10), "M6: no banner on the baby station")
        room.tap()
        let status = app.staticTexts["soundPlayStatus"]
        XCTAssertTrue(status.waitForExistence(timeout: 10), "M6: Room didn't open on the baby station")
        XCTAssertEqual(
            status.label, "Off while this iPhone is listening in the room", "M6: Sounds doesn't say why it's off")
        XCTAssertFalse(app.buttons["soundPlayButton"].isEnabled, "M6: Play works on the baby station")
        XCTAssertFalse(app.segmentedControls["soundType"].isEnabled, "M6: the sound can be picked")
        row.tap()
        XCTAssertTrue(stopStation.waitForExistence(timeout: 10), "M6: the row didn't open the station")
        app.buttons["closeBabyStation"].tap()
        XCTAssertTrue(banner.waitForExistence(timeout: 10), "M6: the station's screen didn't close")
        banner.tap()
        XCTAssertTrue(stopStation.waitForExistence(timeout: 10), "M6: the banner didn't open the station")
        stopStation.tap()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: banner)
        expectation(for: NSPredicate(format: "value == ''"), evaluatedWith: room)
        waitForExpectations(timeout: 10)
    }
}
