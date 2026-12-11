import Foundation
import Testing

@testable import BabyTabsCore

private func instant(_ iso: String) -> Date {
    try! Date(iso, strategy: .iso8601)
}

struct BreastRecommendationTests {
    private let start = instant("2026-07-02T14:00:00Z")

    @Test func returnsNilWhenNoPreviousSession() {
        #expect(BreastRecommendation.recommend(segments: nil) == nil)
    }

    @Test func returnsNilWhenSegmentsEmpty() {
        #expect(BreastRecommendation.recommend(segments: []) == nil)
    }

    @Test func returnsRightWhenPreviousSessionUsedLeftOnly() {
        let segments = [BreastSegment(side: .left, startedAt: start, endedAt: start.addingTimeInterval(12 * 60))]
        #expect(BreastRecommendation.recommend(segments: segments) == .right)
    }

    @Test func returnsLeftWhenPreviousSessionUsedRightOnly() {
        let segments = [BreastSegment(side: .right, startedAt: start, endedAt: start.addingTimeInterval(12 * 60))]
        #expect(BreastRecommendation.recommend(segments: segments) == .left)
    }

    @Test func returnsSideWithLessTimeWhenBothSidesUsed() {
        let segments = [
            BreastSegment(side: .left, startedAt: start, endedAt: start.addingTimeInterval(12 * 60)),
            BreastSegment(
                side: .right, startedAt: start.addingTimeInterval(12 * 60), endedAt: start.addingTimeInterval(16 * 60)),
        ]
        #expect(BreastRecommendation.recommend(segments: segments) == .right)
    }

    @Test func returnsOppositeOfStartingSideWhenTiedAndStartedLeft() {
        let segments = [
            BreastSegment(side: .left, startedAt: start, endedAt: start.addingTimeInterval(8 * 60)),
            BreastSegment(
                side: .right, startedAt: start.addingTimeInterval(8 * 60), endedAt: start.addingTimeInterval(16 * 60)),
        ]
        #expect(BreastRecommendation.recommend(segments: segments) == .right)
    }

    @Test func returnsOppositeOfStartingSideWhenTiedAndStartedRight() {
        let segments = [
            BreastSegment(side: .right, startedAt: start, endedAt: start.addingTimeInterval(8 * 60)),
            BreastSegment(
                side: .left, startedAt: start.addingTimeInterval(8 * 60), endedAt: start.addingTimeInterval(16 * 60)),
        ]
        #expect(BreastRecommendation.recommend(segments: segments) == .left)
    }
}
