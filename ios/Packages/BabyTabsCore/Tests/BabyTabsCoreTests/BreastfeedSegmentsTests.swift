import Foundation
import Testing

@testable import BabyTabsCore

// Mirrors `frontend/src/lib/breastfeed-segments.test.ts` case for case. The PWA's rows are
// `datetime-local` strings, so its "unparseable timestamp" cases have no Swift counterpart: a row's
// time is a `Date` or unset, and unset is the blank case below.

/// "08:20" on 2026-07-02 (UTC; the rules only compare instants).
private func t(_ time: String) -> Date { APIDate.parse("2026-07-02T\(time.count == 5 ? time + ":00" : time)Z")! }

private func segment(_ side: BreastSide, _ start: String?, _ end: String?) -> EditableSegment {
    EditableSegment(side: side, startedAt: start.map(t), endedAt: end.map(t))
}

private func validate(_ rows: [EditableSegment]) -> SegmentValidationError? { BreastfeedSegments.validate(rows) }

@Suite struct BreastfeedSegmentsValidateTests {
    @Test func acceptsASingleCompleteSegment() {
        #expect(validate([segment(.left, "08:00", "08:20")]) == nil)
    }

    @Test func acceptsConsecutiveSegmentsThatTouchExactly() {
        #expect(validate([segment(.left, "08:00", "08:20"), segment(.right, "08:20", "08:35")]) == nil)
    }

    @Test func acceptsAGapBetweenSegmentsWhichIsAPause() {
        #expect(validate([segment(.left, "08:00", "08:10"), segment(.left, "08:25", "08:35")]) == nil)
    }

    @Test func acceptsAZeroLengthSegment() {
        #expect(validate([segment(.left, "08:00", "08:00")]) == nil)
    }

    @Test func rejectsAnEmptyList() {
        #expect(validate([]) == SegmentValidationError(rule: .empty, index: nil))
    }

    @Test func rejectsMoreThanTheMaximumNumberOfSegments() {
        let tooMany = (0...BreastfeedSegments.maxSegments).map { i in
            segment(.left, String(format: "%02d:00", 2 + i), String(format: "%02d:30", 2 + i))
        }
        #expect(tooMany.count == 21)
        #expect(validate(tooMany) == SegmentValidationError(rule: .overMax, index: nil))
    }

    @Test func rejectsARowWithABlankStartNamingThatRow() {
        #expect(
            validate([segment(.left, "08:00", "08:20"), segment(.right, nil, "08:35")])
                == SegmentValidationError(rule: .incomplete, index: 1))
    }

    @Test func rejectsARowWithABlankEndNamingThatRow() {
        #expect(validate([segment(.left, "08:00", nil)]) == SegmentValidationError(rule: .incomplete, index: 0))
    }

    @Test func doesNotLetABlankRowMaskALaterOverlapCheck() {
        #expect(
            validate([segment(.left, nil, nil), segment(.right, "08:00", "08:30")])
                == SegmentValidationError(rule: .incomplete, index: 0))
    }

    @Test func rejectsASegmentThatEndsBeforeItStarts() {
        #expect(
            validate([segment(.left, "08:20", "08:00")]) == SegmentValidationError(rule: .endsBeforeStart, index: 0))
    }

    @Test func rejectsOverlappingSegmentsNamingTheLaterRow() {
        #expect(
            validate([segment(.left, "08:00", "08:20"), segment(.right, "08:10", "08:35")])
                == SegmentValidationError(rule: .overlapping, index: 1))
    }

    @Test func rejectsSegmentsGivenOutOfOrderRatherThanSortingThem() {
        #expect(
            validate([segment(.left, "09:00", "09:20"), segment(.right, "08:00", "08:30")])
                == SegmentValidationError(rule: .overlapping, index: 1))
    }

    // Rule precedence matches the service.

    @Test func reportsOverMaxBeforeAnyPerRowProblem() {
        let tooMany = Array(repeating: segment(.left, nil, "08:00"), count: BreastfeedSegments.maxSegments + 1)
        #expect(validate(tooMany) == SegmentValidationError(rule: .overMax, index: nil))
    }

    @Test func reportsAnIncompleteRowBeforeAnInvertedOneLaterInTheList() {
        #expect(
            validate([segment(.left, nil, nil), segment(.right, "09:00", "08:00")])
                == SegmentValidationError(rule: .incomplete, index: 0))
    }

    @Test func reportsAnInvertedRowBeforeAnOverlapItAlsoCauses() {
        #expect(
            validate([segment(.left, "08:30", "08:00"), segment(.right, "08:10", "08:40")])
                == SegmentValidationError(rule: .endsBeforeStart, index: 0))
    }
}

@Suite struct BreastfeedSegmentsSummaryTests {
    @Test func totalsMinutesPerSideAndOverall() {
        #expect(
            BreastfeedSegments.summarize([segment(.left, "08:00", "08:20"), segment(.right, "08:20", "08:35")])
                == SegmentSummary(
                    totalMinutes: 35, leftMinutes: 20, rightMinutes: 15, startedAt: t("08:00"), endedAt: t("08:35")))
    }

    @Test func sumsTwoStretchesOnTheSameSide() {
        let summary = BreastfeedSegments.summarize([segment(.left, "08:00", "08:10"), segment(.left, "08:25", "08:35")])
        #expect(summary.leftMinutes == 20 && summary.rightMinutes == 0)
    }

    @Test func excludesThePauseGapFromTheTotalsButNotFromTheWindow() {
        let summary = BreastfeedSegments.summarize([segment(.left, "08:00", "08:10"), segment(.left, "08:20", "08:30")])
        #expect(summary.totalMinutes == 20)
        #expect(summary.startedAt == t("08:00") && summary.endedAt == t("08:30"))
    }

    @Test func ignoresIncompleteRows() {
        let summary = BreastfeedSegments.summarize([segment(.left, "08:00", "08:20"), segment(.right, "08:20", nil)])
        #expect(summary.totalMinutes == 20 && summary.rightMinutes == 0)
        #expect(summary.endedAt == t("08:20"))
    }

    @Test func reportsZerosAndNoWindowWhenNothingIsComplete() {
        #expect(BreastfeedSegments.summarize([segment(.left, nil, nil)]) == SegmentSummary())
    }

    @Test func roundsOncePerSideAsTheBackendDoes() {
        // Two 30-second stretches: rounding each would give 2 (or 0); the side's summed 1.0 gives 1.
        let summary = BreastfeedSegments.summarize([
            segment(.left, "08:00:00", "08:00:30"), segment(.left, "08:01:00", "08:01:30"),
        ])
        #expect(summary.leftMinutes == 1)
    }
}

@Suite struct BreastfeedSegmentsConversionTests {
    @Test func turnsAFetchedSessionIntoOneEditableRowPerSegmentInOrder() {
        let rows = BreastfeedSegments.toEditable([
            BreastSegment(side: .left, startedAt: t("06:00"), endedAt: t("06:20")),
            BreastSegment(side: .right, startedAt: t("06:20"), endedAt: t("06:35")),
        ])
        #expect(rows.map(\.side) == [.left, .right])
        #expect(rows.first?.startedAt == t("06:00"))
        #expect(rows.last?.endedAt == t("06:35"))
    }

    @Test func dropsAnUnclosedSegmentRatherThanMakingARowWithABlankEnd() {
        let rows = BreastfeedSegments.toEditable([
            BreastSegment(side: .left, startedAt: t("06:00"), endedAt: t("06:20")),
            BreastSegment(side: .right, startedAt: t("06:20"), endedAt: nil),
        ])
        #expect(rows == [EditableSegment(side: .left, startedAt: t("06:00"), endedAt: t("06:20"))])
    }

    @Test func producesRowsThatValidateSoAFreshlyLoadedSessionCanBeSavedUntouched() {
        let rows = BreastfeedSegments.toEditable([
            BreastSegment(side: .left, startedAt: t("06:00"), endedAt: t("06:20")),
            BreastSegment(side: .right, startedAt: t("06:25"), endedAt: t("06:35")),
        ])
        #expect(rows.count == 2)
        #expect(validate(rows) == nil)
    }

    @Test func returnsNoRowsForASessionWithNoSegments() {
        #expect(BreastfeedSegments.toEditable([]).isEmpty)
    }

    // D3: an untouched row keeps its exact instant, seconds included.
    @Test func keepsFullPrecisionThroughTheRoundTrip() {
        let fetched = [BreastSegment(side: .left, startedAt: t("06:00:17.25"), endedAt: t("06:20:41"))]
        #expect(BreastfeedSegments.toRequest(BreastfeedSegments.toEditable(fetched)) == fetched)
    }

    @Test func convertsEachRowToTheWireShapeKeepingSideAndOrder() {
        let request = BreastfeedSegments.toRequest([
            segment(.left, "08:00", "08:20"), segment(.right, "08:20", "08:35"),
        ])
        #expect(
            request == [
                BreastSegment(side: .left, startedAt: t("08:00"), endedAt: t("08:20")),
                BreastSegment(side: .right, startedAt: t("08:20"), endedAt: t("08:35")),
            ])
    }

    // PWA `addSegment`: a blank row on the last row's side, Left on an empty list.
    @Test func aNewRowIsBlankOnTheLastRowsSide() {
        #expect(
            BreastfeedSegments.adding(to: [segment(.left, "08:00", "08:20"), segment(.right, "08:20", "08:35")]).last
                == segment(.right, nil, nil))
        #expect(BreastfeedSegments.adding(to: []) == [segment(.left, nil, nil)])
    }
}
