import Foundation
import Testing

@testable import BabyTabsCore

// The pure `TodayRules` halves of TodayStatusRowsTests (SWF-57, SWF-62); the rows' copy stays there.

private let allPrefs = HouseholdPreferences(
    trackSleep: true, trackFeed: true, trackDiaper: true, trackVitaminD: true, trackDevelopment: true,
    vitaminDWarningEnabled: true, vitaminDWarningHour: 12
)
private let nothingRunning = RunningSessions(sleep: false, feed: false)

// SWF-62: the quick-action bar's VoiceOver values, moved down from TrackingUITests.
@Suite struct QuickActionMarkTests {
    @Test func aRunningSessionMarksItsKindOnly() {
        let both = RunningSessions(sleep: true, feed: true)
        #expect(TodayRules.quickActionMark(.sleep, running: both, vitaminDGiven: false) == .running)
        #expect(TodayRules.quickActionMark(.breastfeed, running: both, vitaminDGiven: false) == .running)
        #expect(TodayRules.quickActionMark(.bottle, running: both, vitaminDGiven: false) == QuickActionMark.none)
        #expect(TodayRules.quickActionMark(.diaper, running: both, vitaminDGiven: false) == QuickActionMark.none)
        #expect(
            TodayRules.quickActionMark(.sleep, running: nothingRunning, vitaminDGiven: true) == QuickActionMark.none)
        #expect(
            TodayRules.quickActionMark(.breastfeed, running: .init(sleep: true, feed: false), vitaminDGiven: false)
                == QuickActionMark.none)
    }

    @Test func vitaminDIsMarkedGivenTodayOnceLogged() {
        #expect(TodayRules.quickActionMark(.vitaminD, running: nothingRunning, vitaminDGiven: true) == .givenToday)
        #expect(
            TodayRules.quickActionMark(.vitaminD, running: .init(sleep: true, feed: true), vitaminDGiven: false)
                == QuickActionMark.none)
    }
}

@Suite struct StatusRowKindsTests {
    @Test func todayFollowsTheTileRule() {
        #expect(
            TodayRules.statusRowKinds(allPrefs, running: nothingRunning, totalKinds: [], isToday: true) == [
                .sleep, .feed, .diaper, .vitaminD,
            ])
        var noSleep = allPrefs
        noSleep.trackSleep = false
        #expect(
            TodayRules.statusRowKinds(noSleep, running: nothingRunning, totalKinds: [.sleep], isToday: true) == [
                .feed, .diaper, .vitaminD,
            ])
        #expect(
            TodayRules.statusRowKinds(noSleep, running: .init(sleep: true, feed: false), totalKinds: [], isToday: true)
                == [.sleep, .feed, .diaper, .vitaminD])
    }

    @Test func nothingTrackedDropsTheBlock() {
        let none = HouseholdPreferences(
            trackSleep: false, trackFeed: false, trackDiaper: false, trackVitaminD: false, trackDevelopment: false,
            vitaminDWarningEnabled: false, vitaminDWarningHour: 12)
        #expect(TodayRules.statusRowKinds(none, running: nothingRunning, totalKinds: [], isToday: true).isEmpty)
    }

    @Test func aPastDayKeepsTheKindsWithATotal() {
        #expect(
            TodayRules.statusRowKinds(
                allPrefs, running: .init(sleep: true, feed: true), totalKinds: [.feed, .diapers], isToday: false) == [
                    .feed, .diaper,
                ])
    }
}
