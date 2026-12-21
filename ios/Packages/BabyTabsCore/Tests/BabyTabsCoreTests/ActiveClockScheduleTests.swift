import Foundation
import Testing

@testable import BabyTabsCore

@Suite struct ActiveClockScheduleTests {
    private let base = Date(timeIntervalSinceReferenceDate: 820_000_020)  // a whole minute
    private let margin = ActiveClockSchedule.margin

    private func at(_ seconds: TimeInterval) -> Date { base.addingTimeInterval(seconds) }

    @Test func todayTicksOnTheNextWallClockMinute() {
        #expect(ActiveClockSchedule.nextTodayTick(after: at(0), recomputeAt: nil) == at(60 + margin))
        #expect(ActiveClockSchedule.nextTodayTick(after: at(12.3), recomputeAt: nil) == at(60 + margin))
        #expect(ActiveClockSchedule.nextTodayTick(after: at(59.99), recomputeAt: nil) == at(60 + margin))
        // Woken just past the boundary: the following minute, never the one just handled.
        #expect(ActiveClockSchedule.nextTodayTick(after: at(60 + margin), recomputeAt: nil) == at(120 + margin))
    }

    @Test func wallClockMinutesAreWholeUTCMinutes() {
        let now = Date(timeIntervalSince1970: 1_798_000_035)  // :15 past a UTC minute
        let next = ActiveClockSchedule.nextTodayTick(after: now, recomputeAt: nil)
        #expect(abs(next.timeIntervalSince1970 - (1_798_000_080 + margin)) < 0.001)
    }

    @Test func aSoonerRecomputeBoundaryWins() {
        #expect(ActiveClockSchedule.nextTodayTick(after: at(10), recomputeAt: at(20)) == at(21))
        #expect(ActiveClockSchedule.nextTodayTick(after: at(10), recomputeAt: at(10)) == at(11))
        // Later than the minute: the minute still ticks first.
        #expect(ActiveClockSchedule.nextTodayTick(after: at(10), recomputeAt: at(300)) == at(60 + margin))
    }

    @Test func aPassedRecomputeBoundaryIsIgnored() {
        #expect(ActiveClockSchedule.nextTodayTick(after: at(30), recomputeAt: at(29)) == at(60 + margin))
    }

    @Test func minuteFlipsLandWhereTheRoundedMinuteChanges() {
        let anchor = at(7)
        #expect(ActiveClockSchedule.nextMinuteFlip(after: anchor, anchor: anchor) == at(37 + margin))
        #expect(ActiveClockSchedule.nextMinuteFlip(after: at(36.9), anchor: anchor) == at(37 + margin))
        #expect(ActiveClockSchedule.nextMinuteFlip(after: at(37 + margin), anchor: anchor) == at(97 + margin))
        #expect(ActiveClockSchedule.nextMinuteFlip(after: at(3_600), anchor: anchor) == at(3_637 + margin))
        // A start in the future (clock skew): the first flip, not one before the anchor.
        #expect(ActiveClockSchedule.nextMinuteFlip(after: at(0), anchor: at(500)) == at(530 + margin))
    }

    @Test func theFlipIsWhereRoundedElapsedMinutesIncrement() {
        let anchor = at(0)
        var now = at(0)
        for _ in 0..<5 {
            let flip = ActiveClockSchedule.nextMinuteFlip(after: now, anchor: anchor)
            let before = Int((flip.addingTimeInterval(-2 * margin).timeIntervalSince(anchor) / 60).rounded())
            let after = Int((flip.timeIntervalSince(anchor) / 60).rounded())
            #expect(after == before + 1)
            now = flip
        }
    }
}
