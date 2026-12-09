import XCTest

/// SWF-57: Today's read-only status block (one row per kind) in place of the status cards, Next nap
/// card and summary card. Logging stays in the quick-action bar.
final class TodayStatusUITests: LocalUITestCase {
    private static let sampleNow = ["-babytabs-now", "2026-12-09T14:30:00+01:00"]

    /// AC1: the timeline starts at least 100 pt higher than with the cards (512 pt on an iPhone 17 with the sample seed).
    func testTimelineStartsHigherThanWithTheCards() {
        let app = launch(locale: "en", mode: .seedSample, extraArguments: Self.sampleNow)
        waitForHome(app)
        let timeline = app.descendants(matching: .any)["timeline"]
        XCTAssertTrue(timeline.waitForExistence(timeout: 10))
        let top = timeline.frame.minY
        print("SWF-57 timeline minY: \(top)")
        shot(app, "ac1-today")
        XCTAssertLessThanOrEqual(top, 412, "timeline starts at \(top) pt")
    }
}
