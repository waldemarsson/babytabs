import XCTest

/// R5/R6: the Sleep card above the status list (SWF-78), the Sleep plan it opens (a press on its track
/// doesn't), and its columns following a sleep started, marked night (SWF-71) and stopped from the
/// quick-action bar; the plan's day strip and nap count (SWF-72); the sleep drawer's Sounds row, the Sounds
/// sheet, Today's Sounds button and stop-with-sleep (SWF-74); then the baby monitor (SWF-156).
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

        // C3: holding the track shows its bubble and opens nothing; a quick tap on the card does.
        let sheet = app.descendants(matching: .any)["sleepPlanSheet"]
        app.descendants(matching: .any)["sleepTrack"].press(forDuration: 1.0)
        XCTAssertTrue(app.buttons["quickAction-sleep"].isHittable, "C3: pressing the track covered Today")
        XCTAssertFalse(sheet.exists, "C3: pressing the track opened the Sleep plan")
        line.tap()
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

        // SWF-74: the Sounds row above Stop plays in place and opens the Sounds sheet.
        let soundsRow = app.buttons["soundsRow"]
        XCTAssertTrue(soundsRow.waitForExistence(timeout: 10), "S1: no Sounds row in the sleep drawer")
        XCTAssertLessThanOrEqual(soundsRow.frame.maxY, stop.frame.minY, "S1: Sounds row isn't above Stop sleep")
        XCTAssertTrue(app.buttons["monitorRow"].exists, "M1: no monitor row next to Sounds")
        let rowPlay = app.buttons["soundsRowPlayButton"]
        rowPlay.tap()
        expectation(for: NSPredicate(format: "value == 'Playing'"), evaluatedWith: rowPlay)
        waitForExpectations(timeout: 10)
        soundsRow.tap()
        let sounds = app.descendants(matching: .any)["soundsSheet"]
        XCTAssertTrue(sounds.waitForExistence(timeout: 10), "S2: the row didn't open Sounds")
        for id in [
            "sound-white", "sound-pink", "sound-brown", "soundTimer", "soundVolume", "stopWithSleepToggle",
            "soundPlayButton", "soundRoutePicker", "soundSafetyNote",
        ] {
            XCTAssertTrue(app.descendants(matching: .any)[id].exists, "S2: Sounds has no \(id)")
        }
        XCTAssertTrue(app.buttons["sound-brown"].isSelected, "S2: Brown isn't the default")
        app.buttons["sound-pink"].tap()
        XCTAssertTrue(app.buttons["sound-pink"].isSelected, "S2: Pink not selected")
        app.segmentedControls["soundTimer"].buttons["Off"].tap()
        let status = app.staticTexts["soundPlayStatus"]
        expectation(for: NSPredicate(format: "label == 'Pink noise · plays until stopped'"), evaluatedWith: status)
        waitForExpectations(timeout: 10)
        dismissSheet(app)
        let soundsButton = app.buttons["soundsButton"]
        XCTAssertTrue(soundsButton.waitForExistence(timeout: 10), "S3: no Sounds button on Today")
        XCTAssertEqual(soundsButton.value as? String, "Playing", "S3: Today's Sounds button doesn't show playing")

        // Stopping the sleep stops the sound ("Stop sound when sleep stops" is on by default).
        app.buttons["runningSleepRow"].tap()
        XCTAssertTrue(stop.waitForExistence(timeout: 10), "S4: no sleep drawer")
        stop.tap()
        sleepColumns(app, contain: "Next nap")
        expectation(for: NSPredicate(format: "value == 'Not playing'"), evaluatedWith: soundsButton)
        waitForExpectations(timeout: 10)
        babyMonitor(app)
    }

    /// SWF-156: the header button, the role picker, both stations and Today's banner. The other iPhone is
    /// `DemoMonitorNetwork`, a quiet room at 84%.
    private func babyMonitor(_ app: XCUIApplication) {
        let banner = app.buttons["monitorBanner"]
        let button = app.buttons["monitorButton"]
        XCTAssertFalse(banner.exists, "M1: a banner with nothing running")
        XCTAssertEqual(button.value as? String, "Off", "M1: the button says it runs")
        button.tap()
        let station = app.buttons["listenToStation"]
        XCTAssertTrue(station.waitForExistence(timeout: 10), "M2: no station to listen to")
        XCTAssertTrue(station.label.contains("Freja's room ready · 84% battery"), "M2: \(station.label)")
        station.tap()
        let state = app.staticTexts["monitorState"]
        XCTAssertTrue(state.waitForExistence(timeout: 10), "M3: one tap didn't connect")
        expectation(for: NSPredicate(format: "label == 'Quiet · Waiting for sound'"), evaluatedWith: state)
        waitForExpectations(timeout: 10)
        app.buttons["muteAlertsButton"].tap()
        XCTAssertTrue(app.buttons["muteAlertsButton"].isSelected, "M3: mute did nothing")
        dismissSheet(app)
        XCTAssertTrue(banner.waitForExistence(timeout: 10), "M4: no banner while monitoring")
        XCTAssertTrue(banner.label.contains("Quiet · Nursery 84% · Alerts muted"), "M4: \(banner.label)")
        banner.tap()
        let stop = app.buttons["stopMonitoring"]
        XCTAssertTrue(stop.waitForExistence(timeout: 10), "M4: the banner didn't open the sheet")
        stop.tap()

        app.buttons["becomeBabyStation"].tap()
        XCTAssertTrue(app.staticTexts["monitorSafetyNote"].waitForExistence(timeout: 10), "M5: no start screen")
        app.buttons["startBabyStation"].tap()
        let stopStation = app.buttons["stopBabyStation"]
        XCTAssertTrue(stopStation.waitForExistence(timeout: 10), "M5: no baby station screen")
        app.buttons["closeBabyStation"].tap()
        XCTAssertTrue(banner.waitForExistence(timeout: 10), "M6: no banner on the baby station")
        app.buttons["soundsButton"].tap()
        XCTAssertTrue(app.staticTexts["soundsBlocked"].waitForExistence(timeout: 10), "M6: Sounds doesn't say why")
        for id in ["soundPlayButton", "sound-white"] {
            XCTAssertFalse(app.buttons[id].isEnabled, "M6: \(id) works on the baby station")
        }
        dismissSheet(app)
        banner.tap()
        XCTAssertTrue(stopStation.waitForExistence(timeout: 10), "M6: the banner didn't open the station")
        stopStation.tap()
        expectation(for: NSPredicate(format: "value == 'Off'"), evaluatedWith: button)
        waitForExpectations(timeout: 10)
        XCTAssertFalse(banner.exists, "M7: a banner after stopping")
    }
}
