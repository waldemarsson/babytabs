import XCTest

/// SWF-78 evidence: Today's Sleep card (design C2) asleep, awake, at bedtime, past the window and
/// without a prediction; Ultra-Dim; Swedish large text. Seeded sleep (naps 09:00, 12:45, 16:30; night 19:30–06:30).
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

    /// A night sleep started at 19:40 and seen at 21:47 (the store kept, the clock moved on).
    private func night(locale: String) -> XCUIApplication {
        let start = launch("evening", at: "19:40", locale: locale)
        start.buttons["quickAction-sleep"].tap()
        sleepColumns(start, contain: locale == "en" ? "Usually wakes" : "Brukar vakna")
        start.terminate()
        let app = launch(
            locale: locale, mode: .keepStore,
            extraArguments: ["-babytabs-now", "2026-11-20T21:47:00+01:00", "-babytabs-night-mode", "NO"])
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
        shot(off, "ac4-no-prediction-sv")
    }

    /// AC5: Ultra-Dim; Swedish XXXL and AccessibilityXL.
    func testUltraDimAndLargeText() {
        let dim = launch("asleep", at: "09:40", locale: "sv", nightMode: true)
        shot(dim, "ac5-ultradim-sv")
        dim.terminate()

        for (size, name) in [
            ("UICTContentSizeCategoryXXXL", "xxxl"), ("UICTContentSizeCategoryAccessibilityXL", "axl"),
        ] {
            let text = ["-UIPreferredContentSizeCategoryName", size]
            let plain = launch("asleep", at: "09:40", locale: "sv", extra: text)
            shot(plain, "ac5-\(name)-asleep-sv")
            plain.terminate()
            let awake = launch("awake", at: "10:30", locale: "sv", extra: text)
            shot(awake, "ac5-\(name)-awake-sv")
            awake.terminate()
        }
    }
}
