import Foundation
import Testing

@testable import BabyTabs

// Today's status block (SWF-57): one read-only row per kind, the old card's "now" on the left and
// the old summary's total on the right.

private func d(_ iso: String) -> Date { APIDate.parse(iso)! }
private let en = TodayFormat(language: "en")
private let sv = TodayFormat(language: "sv")
private let now = d("2026-07-31T12:00:00Z")  // 14:00 Stockholm
private let allPrefs = HouseholdPreferences(
    trackSleep: true, trackFeed: true, trackDiaper: true, trackVitaminD: true, trackDevelopment: true,
    vitaminDWarningEnabled: true, vitaminDWarningHour: 12
)
private let nothingRunning = RunningSessions(sleep: false, feed: false)

private func event(_ id: String, _ at: String, _ detail: EventDetail, endedAt: String? = nil) -> TimelineEvent {
    TimelineEvent(
        id: id, at: d(at), endedAt: endedAt.map(d) ?? d(at), detail: detail, loggedByInitial: "A", dayMinutes: nil)
}

private func model(_ change: (inout TodayViewModel) -> Void = { _ in }) -> TodayViewModel {
    var m = TodayViewModel(diaperCounts: .zero, events: [], fetchedAt: now, date: "2026-07-31")
    change(&m)
    return m
}

/// A morning with a nap, a breastfeed, a bottle and two diapers.
private let busyDay = model {
    $0.awakeSince = d("2026-07-31T10:40:00Z")
    $0.lastFeed = LastFeed(
        detail: .breastfeed(durationMinutes: 20, leftMinutes: 12, rightMinutes: 8), at: d("2026-07-31T11:12:00Z"))
    $0.lastDiaper = DiaperSummary(diaperType: .poop, size: .large, at: d("2026-07-31T10:00:00Z"))
    $0.diaperCounts = DiaperCounts(total: 2, pee: 1, poop: 1, empty: 0)
    $0.vitaminD = VitaminDSummary(eventId: "v1", at: d("2026-07-31T06:30:00Z"), loggedByName: "Ada")
    $0.events = [
        event(
            "f1", "2026-07-31T11:12:00Z", .breastfeed(durationMinutes: 20, leftMinutes: 12, rightMinutes: 8),
            endedAt: "2026-07-31T11:32:00Z"),
        event("s1", "2026-07-31T09:30:00Z", .sleep(durationMinutes: 70), endedAt: "2026-07-31T10:40:00Z"),
        event("b1", "2026-07-31T07:00:00Z", .bottle(amountMl: 120)),
        event("p1", "2026-07-31T10:00:00Z", .diaper(.poop, size: .large)),
        event("p2", "2026-07-31T06:00:00Z", .diaper(.pee, size: .small)),
        event("v1", "2026-07-31T06:30:00Z", .vitaminD(drops: 5)),
    ]
}

@Suite struct StatusRowsTests {
    private func rows(
        _ m: TodayViewModel, _ preferences: HouseholdPreferences? = allPrefs, isToday: Bool = true,
        format: TodayFormat = en, late: Bool = false, missed: Bool = false
    ) -> [StatusRow] {
        format.statusRows(
            m, preferences: preferences, isToday: isToday, now: now, vitaminDLate: late, missedVitaminDYesterday: missed
        )
    }

    @Test func oneRowPerKindWithStatusAndTotal() {
        #expect(
            rows(busyDay) == [
                StatusRow(
                    kind: .sleep, status: TileStatus(value: "Awake", meta: "1h 20m ago"),
                    total: TileStatus(value: "1h 10m", meta: "1 nap"), icon: .sleep),
                StatusRow(
                    kind: .feed, status: TileStatus(value: "L12/R8", meta: "48 min ago"),
                    total: TileStatus(value: "20 min · 120 ml", meta: "2 feeds"), icon: .breastfeed),
                StatusRow(
                    kind: .diaper, status: TileStatus(value: "Large Poop", meta: "2h ago"),
                    total: TileStatus(value: "2", meta: "1 pee · 1 poop"), icon: .diaper),
                StatusRow(
                    kind: .vitaminD, status: TileStatus(value: "Ada", meta: "08:30"), total: nil, icon: .vitaminD),
            ])
    }

    @Test func swedish() {
        let feed = rows(busyDay, format: sv)[1]
        #expect(feed.status == TileStatus(value: "V12/H8", meta: "48 min sedan"))
        #expect(feed.total == TileStatus(value: "20 min · 120 ml", meta: "2 matningar"))
    }

    @Test func nothingLoggedShowsNotYetWithoutTotals() {
        #expect(
            rows(model()) == [
                StatusRow(kind: .sleep, status: TileStatus(value: "Not yet"), icon: .sleep),
                StatusRow(kind: .feed, status: TileStatus(value: "Not yet"), icon: .bottle),
                StatusRow(kind: .diaper, status: TileStatus(value: "Not yet"), icon: .diaper),
                StatusRow(kind: .vitaminD, status: TileStatus(value: "Not given"), icon: .vitaminD),
            ])
    }

    @Test func aRunningSleepFillsItsRowAndItsTotalTicks() {
        let asleep = model {
            $0.runningSleepStartedAt = d("2026-07-31T11:30:00Z")
            $0.events = [
                TimelineEvent(
                    id: "s1", at: d("2026-07-31T11:30:00Z"), endedAt: nil, detail: .sleep(durationMinutes: 20),
                    loggedByInitial: "A", dayMinutes: 20)
            ]
            $0.fetchedAt = d("2026-07-31T11:50:00Z")
        }
        let sleep = rows(asleep)[0]
        #expect(sleep.status == TileStatus(value: "Asleep", meta: "30 min"))
        #expect(sleep.total == TileStatus(value: "30 min", meta: "1 nap"))
        #expect(sleep.running)
    }

    @Test func aRunningBreastfeedFillsItsRow() {
        let feeding = model {
            $0.activeBreastfeed = ActiveBreastfeed(
                currentSide: .left, currentSideStartedAt: d("2026-07-31T11:48:00Z"), isPaused: false)
        }
        #expect(
            rows(feeding)[1]
                == StatusRow(
                    kind: .feed, status: TileStatus(value: "Left", meta: "12 min"), icon: .breastfeed, running: true))
        let paused = model {
            $0.activeBreastfeed = ActiveBreastfeed(currentSide: .right, currentSideStartedAt: nil, isPaused: true)
        }
        #expect(rows(paused)[1].status == TileStatus(value: "Right", meta: "Paused"))
    }

    @Test func aBottleLastShowsTheBottleIcon() {
        let bottle = model { $0.lastFeed = LastFeed(detail: .bottle(amountMl: 90), at: d("2026-07-31T11:00:00Z")) }
        #expect(rows(bottle)[1].icon == .bottle)
        #expect(rows(bottle)[1].status == TileStatus(value: "Bottle", meta: "1h ago"))
    }

    @Test func lateVitaminDWarnsAndNotesYesterday() {
        let row = rows(model(), late: true, missed: true)[3]
        #expect(
            row
                == StatusRow(
                    kind: .vitaminD, status: TileStatus(value: "Not given", meta: "Missed yesterday"), icon: .vitaminD,
                    warning: true))
        // A dose given clears the warning, however late.
        #expect(!rows(busyDay, late: true)[3].warning)
    }

    @Test func untrackedKindsHaveNoRowAndNoTotal() {
        var noFeed = allPrefs
        noFeed.trackFeed = false
        noFeed.trackVitaminD = false
        #expect(rows(busyDay, noFeed).map(\.kind) == [.sleep, .diaper])
    }

    @Test func aRunningSessionKeepsItsRowWithoutATotal() {
        var noSleep = allPrefs
        noSleep.trackSleep = false
        let asleep = model {
            $0.runningSleepStartedAt = d("2026-07-31T11:30:00Z")
            $0.events = [
                TimelineEvent(
                    id: "s1", at: d("2026-07-31T11:30:00Z"), endedAt: nil, detail: .sleep(durationMinutes: 30),
                    loggedByInitial: "A", dayMinutes: 30)
            ]
        }
        let sleep = rows(asleep, noSleep)[0]
        #expect(sleep.kind == .sleep && sleep.running && sleep.total == nil)
    }

    @Test func aPastDayShowsOnlyTotals() {
        #expect(
            rows(busyDay, isToday: false) == [
                StatusRow(kind: .sleep, total: TileStatus(value: "1h 10m", meta: "1 nap"), icon: .sleep),
                StatusRow(kind: .feed, total: TileStatus(value: "20 min · 120 ml", meta: "2 feeds"), icon: .breastfeed),
                StatusRow(kind: .diaper, total: TileStatus(value: "2", meta: "1 pee · 1 poop"), icon: .diaper),
            ])
        // VoiceOver names the kind once: the past day's text is the name, so the icon is silent.
        #expect(rows(busyDay, isToday: false).allSatisfy { !$0.speaksKindName })
        #expect(rows(busyDay).allSatisfy { $0.speaksKindName })
        // Nothing that day: no rows; a running sleep (today's) doesn't reach back.
        #expect(rows(model { $0.runningSleepStartedAt = now }, isToday: false).isEmpty)
    }
}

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

@Suite struct NapHeadlineTests {
    private func prediction(
        _ state: SleepPredictionState, nap: PredictedNap? = nil, wake: PredictedTimeWindow? = nil,
        bedtime: PredictedTimeWindow? = nil
    ) -> SleepPrediction {
        SleepPrediction(
            state: state, confidence: .medium, sampleDays: 10, rollingMaeMinutes: nil, adjustmentReasons: [],
            nextNap: nap,
            expectedWake: wake, remainingNaps: [], projectedBedtime: bedtime, generatedAt: now)
    }

    private let nap = PredictedNap(
        windowStart: d("2026-07-31T12:35:00Z"), pointEstimate: d("2026-07-31T12:50:00Z"),
        windowEnd: d("2026-07-31T13:05:00Z"),
        durationMinMinutes: 30, durationMedianMinutes: 40, durationMaxMinutes: 45)
    private let window = PredictedTimeWindow(
        windowStart: d("2026-07-31T08:15:00Z"), pointEstimate: d("2026-07-31T08:15:00Z"),
        windowEnd: d("2026-07-31T08:15:00Z"))

    @Test func nextNapIsTheWindowAndStatus() {
        #expect(en.napHeadline(prediction(.awake, nap: nap), now: now) == "Next nap 14:35–15:05 · In 35 min")
        #expect(sv.napHeadline(prediction(.awake, nap: nap), now: now) == "Nästa tupplur 14:35–15:05 · Om 35 min")
    }

    @Test func otherStatesShowTheirHeadline() {
        #expect(en.napHeadline(prediction(.asleep, wake: window), now: now) == "Expected wake 10:15")
        #expect(en.napHeadline(prediction(.nightSleep, wake: window), now: now) == "Morning wake 10:15")
        #expect(en.napHeadline(prediction(.awake, bedtime: window), now: now) == "Bedtime 10:15")
    }

    @Test func aWellPastWindowSaysNoSleepWasLoggedInsteadOfATime() {
        var stale = prediction(.awake, bedtime: window)
        stale.noSleepSince = d("2026-07-31T08:15:00Z")
        #expect(en.napHeadline(stale, now: now) == "No sleep logged since 10:15")
        #expect(sv.napHeadline(stale, now: now) == "Ingen sömn loggad sedan 10:15")
    }

    @Test func insufficientDataHasNoLine() {
        #expect(en.napHeadline(prediction(.insufficientData, nap: nap), now: now) == nil)
        #expect(en.napHeadline(prediction(.asleep), now: now) == nil)
    }
}
