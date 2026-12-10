import XCTest

/// Today in Swedish, at default and the largest non-accessibility text size (SWF-57 AC8).
@MainActor
final class TodayScreenshots: LocalUITestCase {
    func testSwedishAndLargeText() {
        let sampleNow = ["-babytabs-now", "2026-12-09T14:30:00+01:00"]
        let sv = launch(locale: "sv", mode: .seedSample, extraArguments: sampleNow)
        waitForHome(sv)
        let feed = sv.descendants(matching: .any)["status-feed"]
        XCTAssertTrue(feed.waitForExistence(timeout: 10))
        XCTAssertTrue(feed.label.contains("matningar"), feed.label)
        shot(sv, "ac8-sv")
        sv.terminate()

        let large = launch(
            locale: "sv", mode: .seedSample,
            extraArguments: sampleNow + [
                "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL",
            ])
        waitForHome(large)
        XCTAssertTrue(large.descendants(matching: .any)["status-feed"].waitForExistence(timeout: 10))
        shot(large, "ac8-sv-xxxlarge")
    }
}
