import XCTest

/// SWF-78 evidence: Today's Sleep card (design C2) asleep, awake, at bedtime, past the window and
/// without a prediction; the press-and-hold bubbles (held with the Debug-only
/// `-babytabs-preview-track-section`, since `press(forDuration:)` lets go before a screenshot);
/// Ultra-Dim; Swedish large text. Seeded sleep (naps 09:00, 12:45, 16:30; night 19:30–06:30).
@MainActor
final class SleepCardScreenshots: LocalUITestCase {
    private func launch(
        _ scenario: String, at time: String, locale: String, nightMode: Bool = false, extra: [String] = []
    ) -> XCUIApplication {
        let app = launch(
            locale: locale, mode: .keepStore,
            extraArguments: [
                "-babytabs-now", "2026-11-20T\(time):00+01:00", "-babytabs-seed-sleep-history", scenario,
                "-babytabs-night-mode", nightMode ? "YES" : "NO",
            ] + extra)
        waitForHome(app)
        XCTAssertTrue(app.descendants(matching: .any)["sleepCard"].waitForExistence(timeout: 10), "no Sleep card")
        return app
    }

    private func held(_ section: String) -> [String] { ["-babytabs-preview-track-section", section] }

    /// A night sleep started at 19:40 and seen at 21:47 (the store kept, the clock moved on).
    private func night(locale: String, extra: [String] = []) -> XCUIApplication {
        let start = launch("evening", at: "19:40", locale: locale)
        start.buttons["quickAction-sleep"].tap()
        sleepColumns(start, contain: locale == "en" ? "Usually wakes" : "Brukar vakna")
        start.terminate()
        let app = launch(
            locale: locale, mode: .keepStore,
            extraArguments: ["-babytabs-now", "2026-11-20T21:47:00+01:00", "-babytabs-night-mode", "NO"] + extra)
        waitForHome(app)
        sleepColumns(app, contain: locale == "en" ? "Usually wakes" : "Brukar vakna")
        return app
    }

    /// AC1/AC2: asleep (nap and night) and awake, in English and Swedish.
    func testAsleepAndAwake() {
        for locale in ["en", "sv"] {
            let nap = launch("asleep", at: "09:40", locale: locale)
            sleepColumns(nap, contain: locale == "en" ? "Usually wakes" : "Brukar vakna")
            shot(nap, "ac1-asleep-nap-\(locale)")
            nap.terminate()

            let awake = launch("awake", at: "10:30", locale: locale)
            sleepColumns(awake, contain: locale == "en" ? "Next nap" : "Nästa tupplur")
            shot(awake, "ac1-awake-\(locale)")
            awake.terminate()

            let asleep = night(locale: locale)
            shot(asleep, "ac1-asleep-night-\(locale)")
            asleep.terminate()
        }
    }

    /// AC2/AC4: the bedtime target, past the window (inside its grace), and no prediction.
    func testBedtimePastWindowAndNoPrediction() {
        for locale in ["en", "sv"] {
            let evening = launch("evening", at: "18:00", locale: locale)
            sleepColumns(evening, contain: locale == "en" ? "Bedtime" : "Läggdags")
            shot(evening, "ac2-bedtime-\(locale)")
            evening.terminate()

            let past = launch("pastWindow", at: "13:20", locale: locale)
            sleepColumns(past, contain: locale == "en" ? "still a good time" : "passar fortfarande bra")
            shot(past, "ac2-past-window-\(locale)")
            past.terminate()
        }
        let off = launch("awake", at: "10:30", locale: "sv", extra: ["-babytabs-nap-prediction", "<false/>"])
        XCTAssertTrue(off.descendants(matching: .any)["sleepCardStats"].exists, "no stats without a prediction")
        XCTAssertFalse(off.descendants(matching: .any)["sleepTrack"].exists, "a track without a prediction")
        shot(off, "ac4-no-prediction-sv")
    }

    /// AC3: each section's bubble, asleep (the night: a nap's wake is a single time, so it has no
    /// window section) and awake, in Swedish; one in English.
    func testBubbles() {
        for section in ["done", "wait", "window"] {
            let asleep = night(locale: "sv", extra: held(section))
            XCTAssertTrue(
                asleep.descendants(matching: .any)["sleepTrackCallout"].waitForExistence(timeout: 10),
                "no asleep \(section) bubble")
            shot(asleep, "ac3-bubble-asleep-\(section)-sv")
            asleep.terminate()

            let awake = launch("awake", at: "10:30", locale: "sv", extra: held(section))
            XCTAssertTrue(
                awake.descendants(matching: .any)["sleepTrackCallout"].waitForExistence(timeout: 10),
                "no awake \(section) bubble")
            shot(awake, "ac3-bubble-awake-\(section)-sv")
            awake.terminate()
        }
        let en = launch("awake", at: "10:30", locale: "en", extra: held("window"))
        XCTAssertTrue(en.descendants(matching: .any)["sleepTrackCallout"].waitForExistence(timeout: 10))
        shot(en, "ac3-bubble-awake-window-en")
    }

    /// AC5: Ultra-Dim with and without a bubble; Swedish XXXL and AccessibilityXL with bubbles.
    func testUltraDimAndLargeText() {
        let dim = launch("asleep", at: "09:40", locale: "sv", nightMode: true)
        shot(dim, "ac5-ultradim-sv")
        dim.terminate()
        let dimHeld = launch("asleep", at: "09:40", locale: "sv", nightMode: true, extra: held("done"))
        XCTAssertTrue(dimHeld.descendants(matching: .any)["sleepTrackCallout"].waitForExistence(timeout: 10))
        shot(dimHeld, "ac5-ultradim-bubble-sv")
        dimHeld.terminate()

        for (size, name) in [
            ("UICTContentSizeCategoryXXXL", "xxxl"), ("UICTContentSizeCategoryAccessibilityXL", "axl"),
        ] {
            let text = ["-UIPreferredContentSizeCategoryName", size]
            let plain = launch("asleep", at: "09:40", locale: "sv", extra: text)
            shot(plain, "ac5-\(name)-asleep-sv")
            plain.terminate()
            let bubble = launch("awake", at: "10:30", locale: "sv", extra: text + held("window"))
            XCTAssertTrue(bubble.descendants(matching: .any)["sleepTrackCallout"].waitForExistence(timeout: 10))
            shot(bubble, "ac5-\(name)-bubble-sv")
            bubble.terminate()
        }
    }
}
