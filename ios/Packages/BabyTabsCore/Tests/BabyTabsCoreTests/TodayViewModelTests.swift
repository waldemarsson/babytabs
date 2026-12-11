import Foundation
import Testing

@testable import BabyTabsCore

// Ports frontend/src/lib/today-view-model.test.ts case by case; each test names its TS `it(...)`.
// Cases about the PWA's two sections (today + yesterday) are adapted to the app's single selected
// day: one view-model per day's `/events?date=` list.

private func d(_ iso: String) -> Date { APIDate.parse(iso)! }

/// 12:30 Stockholm on 2026-07-30, when the fixtures' lists were requested.
private let fetchedAt = d("2026-07-30T10:30:00Z")
private let yesterday = "2026-07-30"

private func prefs(_ change: (inout HouseholdPreferences) -> Void = { _ in }) -> HouseholdPreferences {
    var p = HouseholdPreferences(
        trackSleep: true, trackFeed: true, trackDiaper: true, trackVitaminD: true, trackDevelopment: true,
        vitaminDWarningEnabled: true, vitaminDWarningHour: 14)
    change(&p)
    return p
}

private let allPrefs = prefs()
private let nothingRunning = RunningSessions(sleep: false, feed: false)

private func today(_ change: (inout TodayResponse) -> Void = { _ in }) -> TodayResponse {
    var t = TodayResponse(lastSleep: nil, lastFeed: nil, lastDiaper: nil, diaperCounts: .zero, vitaminD: nil)
    change(&t)
    return t
}

private func dose(_ change: (inout VitaminDSummary) -> Void = { _ in }) -> VitaminDSummary {
    var v = VitaminDSummary(eventId: "v1", at: d("2026-07-30T08:00:00Z"), loggedByName: "Ada")
    change(&v)
    return v
}

private func event(_ change: (inout EventResponse) -> Void = { _ in }) -> EventResponse {
    var e = EventResponse(
        id: "e1", startTime: d("2026-07-30T12:05:00Z"), endTime: d("2026-07-30T12:05:00Z"),
        detail: .bottle(amountMl: 90), loggedByName: "Ada", dayMinutes: nil)
    change(&e)
    return e
}

private func build(
    _ today: TodayResponse = today(), _ events: [EventResponse] = [], date: String = "2026-07-30", at: Date = fetchedAt
) -> TodayViewModel {
    TodayRules.buildTodayViewModel(today: today, events: events, fetchedAt: at, date: date)
}

private func finishedSleep(start: String = "2026-07-30T13:00:00Z", end: String?, minutes: Int?) -> SleepSummary {
    SleepSummary(eventId: "s1", isActive: false, startedAt: d(start), endedAt: end.map(d), durationMinutes: minutes)
}

private let runningSleep = SleepSummary(
    eventId: "s1", isActive: true, startedAt: d("2026-07-30T13:00:00Z"), endedAt: nil, durationMinutes: nil)

private func breastfeed(isActive: Bool, left: Int = 10, right: Int = 0, side: BreastSide?, sideStart: String? = nil)
    -> FeedSummary
{
    .breastfeed(
        .init(
            at: d("2026-07-30T12:05:00Z"), isActive: isActive, leftMinutes: left, rightMinutes: right,
            currentSide: side, currentSideStartedAt: sideStart.map(d), isPaused: false))
}

@Suite struct BuildTodayViewModelTests {
    // TS: 'reports a genuinely empty day as empty'
    @Test func reportsAGenuinelyEmptyDayAsEmpty() {
        let model = build()
        #expect(model.awakeSince == nil && model.activeBreastfeed == nil && model.lastSleep == nil)
        #expect(model.lastFeed == nil && model.lastDiaper == nil && model.events.isEmpty)
        #expect(model.runningSleepStartedAt == nil)
    }

    // TS: 'last sleep › reports a finished sleep'
    @Test func lastSleepReportsAFinishedSleep() {
        let model = build(today { $0.lastSleep = finishedSleep(end: "2026-07-30T14:30:00Z", minutes: 90) })
        #expect(model.lastSleep == LastSleep(durationMinutes: 90, endedAt: d("2026-07-30T14:30:00Z")))
    }

    // TS: 'last sleep › reports no last sleep while one is still running'
    @Test func lastSleepIsNilWhileOneIsRunning() {
        #expect(build(today { $0.lastSleep = runningSleep }).lastSleep == nil)
    }

    // TS: 'last sleep › falls back to the start time when a finished sleep carries no end'
    @Test func lastSleepFallsBackToTheStartWithoutAnEnd() {
        let model = build(today { $0.lastSleep = finishedSleep(end: nil, minutes: nil) })
        #expect(model.lastSleep == LastSleep(durationMinutes: 0, endedAt: d("2026-07-30T13:00:00Z")))
    }

    // TS: "awakeSince › is the last completed sleep's end time"
    @Test func awakeSinceIsTheLastCompletedSleepsEnd() {
        #expect(
            build(today { $0.lastSleep = finishedSleep(end: "2026-07-30T14:30:00Z", minutes: 90) }).awakeSince
                == d("2026-07-30T14:30:00Z"))
    }

    // TS: 'awakeSince › falls back to the start time when a finished sleep carries no end'
    @Test func awakeSinceFallsBackToTheStartWithoutAnEnd() {
        #expect(
            build(today { $0.lastSleep = finishedSleep(end: nil, minutes: nil) }).awakeSince
                == d("2026-07-30T13:00:00Z"))
    }

    // TS: 'awakeSince › is null while a sleep session is still running'
    @Test func awakeSinceIsNilWhileASleepRuns() {
        let model = build(today { $0.lastSleep = runningSleep })
        #expect(model.awakeSince == nil)
        // The PWA's `syncActiveSleepState`: the running sleep's start comes from the server.
        #expect(model.runningSleepStartedAt == d("2026-07-30T13:00:00Z"))
    }

    // TS: 'awakeSince › is null when there is no sleep history at all'
    @Test func awakeSinceIsNilWithNoSleepHistory() {
        #expect(build().awakeSince == nil)
    }

    // TS: 'vitamin D › passes through a taken dose'
    @Test func vitaminDPassesThroughATakenDose() {
        #expect(build(today { $0.vitaminD = dose() }).vitaminD == dose())
    }

    // TS: 'vitamin D › reports null when nothing has been logged for the requested date'
    @Test func vitaminDIsNilWhenNothingWasLogged() {
        #expect(build(today { $0.vitaminD = nil }).vitaminD == nil)
    }

    // TS: 'last feed › reports a bottle'
    @Test func lastFeedReportsABottle() {
        let model = build(today { $0.lastFeed = .bottle(at: d("2026-07-30T12:05:00Z"), amountMl: 90) })
        #expect(model.lastFeed == LastFeed(detail: .bottle(amountMl: 90), at: d("2026-07-30T12:05:00Z")))
        #expect(model.activeBreastfeed == nil)
    }

    // TS: 'last feed › totals both sides of a finished breastfeed'
    @Test func lastFeedTotalsBothSidesOfAFinishedBreastfeed() {
        let model = build(today { $0.lastFeed = breastfeed(isActive: false, left: 10, right: 8, side: nil) })
        #expect(model.lastFeed?.detail == .breastfeed(durationMinutes: 18, leftMinutes: 10, rightMinutes: 8))
        #expect(model.activeBreastfeed == nil)
    }

    // TS: 'last feed › reports a running breastfeed as active instead of as a last feed'
    @Test func lastFeedReportsARunningBreastfeedAsActive() {
        let model = build(
            today { $0.lastFeed = breastfeed(isActive: true, side: .left, sideStart: "2026-07-30T12:05:00Z") })
        #expect(model.lastFeed == nil)
        #expect(
            model.activeBreastfeed
                == ActiveBreastfeed(
                    currentSide: .left, currentSideStartedAt: d("2026-07-30T12:05:00Z"), isPaused: false,
                    leftMinutes: 10))
    }

    // TS: 'last feed › reports no active breastfeed when a running session has no current side'
    @Test func noActiveBreastfeedWithoutACurrentSide() {
        #expect(build(today { $0.lastFeed = breastfeed(isActive: true, side: nil) }).activeBreastfeed == nil)
    }

    // TS: 'timeline events › maps an event onto the timeline shape'
    @Test func mapsAnEventOntoTheTimelineShape() {
        #expect(
            build(today(), [event()]).events == [
                TimelineEvent(
                    id: "e1", at: d("2026-07-30T12:05:00Z"), endedAt: d("2026-07-30T12:05:00Z"),
                    detail: .bottle(amountMl: 90), loggedByInitial: "A", dayMinutes: nil)
            ])
    }

    // TS: 'timeline events › carries each copy's own day minutes when a session is listed on both days'
    // Adapted: one view-model per day.
    @Test func eachDaysCopyCarriesItsOwnDayMinutes() {
        func overnight(_ minutes: Int) -> EventResponse {
            event {
                $0.id = "night"
                $0.startTime = d("2026-07-29T20:00:00Z")
                $0.endTime = d("2026-07-30T04:00:00Z")
                $0.detail = .sleep(durationMinutes: 480, isActive: false)
                $0.dayMinutes = minutes
            }
        }
        #expect(build(today(), [overnight(360)], date: "2026-07-30").events.first?.dayMinutes == 360)
        #expect(build(today(), [overnight(120)], date: "2026-07-29").events.first?.dayMinutes == 120)
    }

    // TS: 'timeline events › stamps the fetch instant and resolves both section dates from it in Stockholm'
    // Adapted: the date is the one the caller fetched for (it resolves today with
    // `AppTimeZone.appDateString`, tested in AppTimeZoneTests), never re-derived from the instant.
    @Test func stampsTheFetchInstantAndTheRequestedDate() {
        let model = build(date: "2026-07-31", at: d("2026-07-30T22:30:00Z"))
        #expect(model.fetchedAt == d("2026-07-30T22:30:00Z"))
        #expect(model.date == "2026-07-31")
    }

    // TS: 'timeline events › drops the end time of a still-running event'
    @Test func dropsTheEndTimeOfARunningEvent() {
        let model = build(
            today(),
            [
                event {
                    $0.endTime = d("2026-07-30T14:00:00Z")
                    $0.detail = .sleep(durationMinutes: 60, isActive: true)
                }
            ])
        #expect(model.events[0].endedAt == nil)
    }

    // TS: 'timeline events › keeps the end time of a finished event'
    @Test func keepsTheEndTimeOfAFinishedEvent() {
        let model = build(
            today(),
            [
                event {
                    $0.endTime = d("2026-07-30T14:00:00Z")
                    $0.detail = .sleep(durationMinutes: 60, isActive: false)
                }
            ])
        #expect(model.events[0].endedAt == d("2026-07-30T14:00:00Z"))
    }

    // TS: 'timeline events › carries every minute field of a breastfeed through to the timeline'
    @Test func carriesEveryBreastfeedMinuteField() {
        let model = build(
            today(),
            [
                event {
                    $0.endTime = d("2026-07-30T12:23:00Z")
                    $0.detail = .breastfeed(durationMinutes: 18, leftMinutes: 10, rightMinutes: 8, isActive: false)
                }
            ])
        #expect(model.events[0].detail == .breastfeed(durationMinutes: 18, leftMinutes: 10, rightMinutes: 8))
    }

    // TS: 'timeline events › carries a diaper type through to the timeline'
    @Test func carriesADiaperType() {
        #expect(
            build(today(), [event { $0.detail = .diaper(.both, size: .large) }]).events[0].detail
                == .diaper(.both, size: .large))
    }

    // TS: 'timeline events › carries a vitamin D dose through to the timeline'
    @Test func carriesAVitaminDDose() {
        #expect(build(today(), [event { $0.detail = .vitaminD(drops: 5) }]).events[0].detail == .vitaminD(drops: 5))
    }

    // TS: 'timeline events › carries a sleep duration through to the timeline'
    @Test func carriesASleepDuration() {
        let model = build(
            today(),
            [
                event {
                    $0.endTime = d("2026-07-30T13:05:00Z")
                    $0.detail = .sleep(durationMinutes: 60, isActive: false)
                }
            ])
        #expect(model.events[0].detail == .sleep(durationMinutes: 60))
    }

    // TS: 'timeline events › uppercases the logger initial'
    @Test func uppercasesTheLoggerInitial() {
        #expect(build(today(), [event { $0.loggedByName = "ada" }]).events[0].loggedByInitial == "A")
    }

    // TS: 'timeline events › falls back to "?" for a missing name' / '… for an empty name'
    @Test(arguments: [nil, ""] as [String?])
    func fallsBackToAQuestionMark(name: String?) {
        #expect(build(today(), [event { $0.loggedByName = name }]).events[0].loggedByInitial == "?")
    }

    // TS: 'timeline events › keeps yesterday in its own section rather than merging it into today'
    // Adapted: a day's view-model holds that day's list and nothing else.
    @Test func aDaysModelHoldsOnlyItsOwnList() {
        let todayModel = build(today(), [event { $0.id = "today-1" }], date: "2026-07-30")
        let yesterdayModel = build(
            today(),
            [
                event {
                    $0.id = "yesterday-1"
                    $0.startTime = d("2026-07-29T22:00:00Z")
                }
            ], date: "2026-07-29")
        #expect(todayModel.events.map(\.id) == ["today-1"])
        #expect(yesterdayModel.events.map(\.id) == ["yesterday-1"])
    }

    // TS: 'timeline events › maps yesterday through the same shape as today'
    // Adapted: a past day's list maps the same way.
    @Test func aPastDayMapsThroughTheSameShape() {
        let model = build(
            today(),
            [
                event {
                    $0.endTime = d("2026-07-29T23:00:00Z")
                    $0.detail = .sleep(durationMinutes: 60, isActive: true)
                    $0.loggedByName = "ada"
                }
            ], date: "2026-07-29")
        #expect(model.events[0].endedAt == nil)
        #expect(model.events[0].detail == .sleep(durationMinutes: 60))
        #expect(model.events[0].loggedByInitial == "A")
    }

    // TS: 'timeline events › reports no yesterday events when the caller omits them' → n/a: the
    // single-day model has no yesterday list.

    // TS: 'passes the last diaper straight through'
    @Test func passesTheLastDiaperStraightThrough() {
        let diaper = DiaperSummary(diaperType: .poop, size: .small, at: d("2026-07-30T11:00:00Z"))
        #expect(build(today { $0.lastDiaper = diaper }).lastDiaper == diaper)
    }

    private func diaper(_ id: String, _ type: DiaperType) -> EventResponse {
        event {
            $0.id = id
            $0.detail = .diaper(type, size: type == .empty ? nil : .small)
        }
    }

    // TS: "diaper counts › takes the server's tally verbatim"
    @Test func takesTheServersDiaperTallyVerbatim() {
        let counts = DiaperCounts(total: 3, pee: 2, poop: 2, empty: 1)
        #expect(build(today { $0.diaperCounts = counts }, [diaper("d1", .pee)]).diaperCounts == counts)
    }

    // TS: 'diaper counts › does not recount from the timeline rows'
    @Test func doesNotRecountDiapersFromTheRows() {
        #expect(build(today(), [diaper("d1", .pee), diaper("d2", .both), diaper("d3", .empty)]).diaperCounts == .zero)
    }

    // TS: 'timeline sections › keeps each section in the order the server returned it'
    @Test func keepsTheServersOrder() {
        let model = build(today(), [event { $0.id = "noon" }, event { $0.id = "breakfast" }])
        #expect(model.events.map(\.id) == ["noon", "breakfast"])
    }

    // TS: 'timeline sections › never moves a row between sections, whatever its timestamp'
    // Adapted: a row outside the date by its timestamp stays; the backend decided the day.
    @Test func neverDropsARowWhateverItsTimestamp() {
        let model = build(
            today(),
            [
                event {
                    $0.id = "night-feed"
                    $0.startTime = d("2026-07-31T23:00:00Z")
                }
            ], date: "2026-07-30")
        #expect(model.events.map(\.id) == ["night-feed"])
    }
}

@Suite struct TodayScreenLayoutTests {
    private func timelineEvent(_ id: String) -> TimelineEvent {
        TimelineEvent(
            id: id, at: d("2026-07-31T12:05:00Z"), endedAt: d("2026-07-31T12:05:00Z"), detail: .bottle(amountMl: 90),
            loggedByInitial: "A", dayMinutes: nil)
    }

    private func model(_ change: (inout TodayViewModel) -> Void = { _ in }) -> TodayViewModel {
        var m = TodayViewModel(diaperCounts: .zero, events: [], fetchedAt: fetchedAt, date: "2026-07-31")
        change(&m)
        return m
    }

    private let activeBreastfeed = ActiveBreastfeed(
        currentSide: .left, currentSideStartedAt: d("2026-07-31T12:00:00Z"), isPaused: false)

    // TS: 'stamps each section with the date it was fetched for' → n/a: no sections; the single
    // list's date is `TodayViewModel.date` (stampsTheFetchInstantAndTheRequestedDate).

    // TS: 'renders both sections, today first, on an ordinary day'
    // Adapted: an ordinary day shows its timeline and no empty card.
    @Test func anOrdinaryDayShowsTheTimeline() {
        let layout = TodayRules.toTodayScreenLayout(model { $0.events = [timelineEvent("t1")] }, isToday: true)
        #expect(layout == TodayScreenLayout(showEmptyCard: false, showTimeline: true, showEmptyDayLine: false))
    }

    // TS: 'drops an empty yesterday rather than rendering a bare heading'
    // Adapted: an empty past day has no timeline, only the past-day line.
    @Test func anEmptyPastDayShowsTheLineNotATimeline() {
        let layout = TodayRules.toTodayScreenLayout(model { $0.awakeSince = d("2026-07-31T09:00:00Z") }, isToday: false)
        #expect(layout == TodayScreenLayout(showEmptyCard: false, showTimeline: false, showEmptyDayLine: true))
    }

    // TS: 'keeps the stat row up on a quiet morning after a busy night'
    // Adapted: today empty → the empty card speaks up (the stat row gates nothing in the PWA or here).
    @Test func aQuietMorningShowsTheEmptyCard() {
        let layout = TodayRules.toTodayScreenLayout(model(), isToday: true)
        #expect(layout.showEmptyCard)
        #expect(!layout.showTimeline)
    }

    // TS: 'shows nothing but the empty card for a brand-new baby'
    @Test func aBrandNewBabyGetsOnlyTheEmptyCard() {
        let layout = TodayRules.toTodayScreenLayout(model(), isToday: true)
        #expect(layout == TodayScreenLayout(showEmptyCard: true, showTimeline: false, showEmptyDayLine: false))
    }

    // TS: 'lets a running breastfeed hold the stat row up with no logged event anywhere'
    @Test func aRunningBreastfeedSuppressesTheEmptyCard() {
        let layout = TodayRules.toTodayScreenLayout(model { $0.activeBreastfeed = activeBreastfeed }, isToday: true)
        #expect(!layout.showEmptyCard)
        #expect(!layout.showTimeline)
    }

    // TS: 'suppresses the empty card while awake, without raising the stat row'
    @Test func awakeSuppressesTheEmptyCard() {
        let layout = TodayRules.toTodayScreenLayout(model { $0.awakeSince = d("2026-07-31T09:00:00Z") }, isToday: true)
        #expect(!layout.showEmptyCard)
        #expect(layout.showEmptyDayLine)
    }

    // New: the card speaks about today only.
    @Test func aPastDayNeverShowsTheEmptyCard() {
        let layout = TodayRules.toTodayScreenLayout(model(), isToday: false)
        #expect(layout == TodayScreenLayout(showEmptyCard: false, showTimeline: false, showEmptyDayLine: true))
    }
}

@Suite struct BuildDailyTotalsTests {
    private let now = d("2026-07-31T15:00:00Z")
    /// Ten minutes before `now`.
    private let fetched = d("2026-07-31T14:50:00Z")

    private func timelineEvent(_ change: (inout TimelineEvent) -> Void = { _ in }) -> TimelineEvent {
        var e = TimelineEvent(
            id: "e1", at: d("2026-07-31T12:05:00Z"), endedAt: d("2026-07-31T12:05:00Z"), detail: .bottle(amountMl: 90),
            loggedByInitial: "A", dayMinutes: nil)
        change(&e)
        return e
    }

    private func sleep(_ minutes: Int, _ change: (inout TimelineEvent) -> Void = { _ in }) -> TimelineEvent {
        timelineEvent {
            $0.detail = .sleep(durationMinutes: minutes)
            change(&$0)
        }
    }

    private func breastfeed(_ left: Int, _ right: Int) -> TimelineEvent {
        timelineEvent { $0.detail = .breastfeed(durationMinutes: left + right, leftMinutes: left, rightMinutes: right) }
    }

    private func totals(_ events: [TimelineEvent], fetchedAt: Date? = nil) -> DailyTotals {
        TodayRules.buildDailyTotals(events, now: now, fetchedAt: fetchedAt ?? fetched)
    }

    // TS: 'reports zeroes for a day with nothing logged'
    @Test func zeroesForAnEmptyDay() {
        #expect(
            totals([]) == DailyTotals(sleepMinutes: 0, sleepCount: 0, breastfeedMinutes: 0, bottleMl: 0, feedCount: 0))
    }

    // TS: 'sums finished sleeps and counts the naps'
    @Test func sumsFinishedSleeps() {
        let t = totals([sleep(90), sleep(45), sleep(30)])
        #expect(t.sleepMinutes == 165 && t.sleepCount == 3)
    }

    // TS: 'ticks a running sleep forward from its served day minutes by the time since the fetch'
    @Test func ticksARunningSleepForward() {
        let running = sleep(20) {
            $0.at = d("2026-07-31T14:30:00Z")
            $0.endedAt = nil
            $0.dayMinutes = 20
        }
        let t = totals([sleep(60) { $0.dayMinutes = 60 }, running])
        #expect(t.sleepMinutes == 90 && t.sleepCount == 2)
    }

    // TS: 'adds only today's minutes for a running sleep that started yesterday'
    @Test func addsOnlyTodaysMinutesForARunningOvernightSleep() {
        let overnight = sleep(317) {
            $0.at = d("2026-07-30T20:00:00Z")
            $0.endedAt = nil
            $0.dayMinutes = 197
        }
        let t = totals([overnight])
        #expect(t.sleepMinutes == 207 && t.sleepCount == 1)
    }

    // TS: 'counts a finished overnight sleep's share of this day once, not its full duration'
    @Test func countsAFinishedOvernightSleepsShareOnce() {
        let overnight = sleep(480) {
            $0.at = d("2026-07-30T20:00:00Z")
            $0.endedAt = d("2026-07-31T04:00:00Z")
            $0.dayMinutes = 360
        }
        let t = totals([overnight, sleep(45) { $0.dayMinutes = 45 }])
        #expect(t.sleepMinutes == 405 && t.sleepCount == 2)
    }

    // TS: 'never subtracts time when the fetch stamp is ahead of now'
    @Test func neverSubtractsWhenTheFetchIsAheadOfNow() {
        let t = totals(
            [
                sleep(15) {
                    $0.at = d("2026-07-31T14:30:00Z")
                    $0.endedAt = nil
                    $0.dayMinutes = 15
                }
            ], fetchedAt: d("2026-07-31T15:10:00Z"))
        #expect(t.sleepMinutes == 15)
    }

    // TS: 'falls back to the served duration for a row without day minutes'
    @Test func fallsBackToTheServedDuration() {
        let t = totals([sleep(30), breastfeed(10, 5)])
        #expect(t.sleepMinutes == 30 && t.breastfeedMinutes == 15)
    }

    // TS: 'sums each breastfeed's day minutes and counts it as a feed even at zero'
    @Test func sumsBreastfeedDayMinutesAndCountsZero() {
        let acrossMidnight = timelineEvent {
            $0.detail = .breastfeed(durationMinutes: 25, leftMinutes: 15, rightMinutes: 10)
            $0.dayMinutes = 15
        }
        let pausedOver = timelineEvent {
            $0.id = "e2"
            $0.endedAt = nil
            $0.detail = .breastfeed(durationMinutes: 20, leftMinutes: 20, rightMinutes: 0)
            $0.dayMinutes = 0
        }
        let t = totals([acrossMidnight, pausedOver])
        #expect(t.breastfeedMinutes == 15 && t.feedCount == 2)
    }

    // TS: 'keeps a running breastfeed's served duration rather than recomputing it'
    @Test func keepsARunningBreastfeedsServedDuration() {
        let running = timelineEvent {
            $0.at = d("2026-07-31T14:00:00Z")
            $0.endedAt = nil
            $0.detail = .breastfeed(durationMinutes: 12, leftMinutes: 12, rightMinutes: 0)
            $0.dayMinutes = 12
        }
        let t = totals([running])
        #expect(t.breastfeedMinutes == 12 && t.feedCount == 1)
    }

    // TS: 'keeps breast minutes and bottle millilitres apart while counting both as feeds'
    @Test func keepsBreastMinutesAndBottleMlApart() {
        let t = totals([breastfeed(10, 8), timelineEvent(), breastfeed(5, 0)])
        #expect(t.breastfeedMinutes == 23 && t.bottleMl == 90 && t.feedCount == 3)
    }

    // TS: 'ignores diaper and vitamin D rows, which are summarised from elsewhere'
    @Test func ignoresDiaperAndVitaminDRows() {
        let t = totals([
            timelineEvent { $0.detail = .diaper(.both, size: .small) },
            timelineEvent { $0.detail = .vitaminD(drops: 5) },
        ])
        #expect(t.feedCount == 0 && t.sleepCount == 0)
    }
}

@Suite struct IsVitaminDLateTests {
    private func late(
        _ at: String, taken vitaminD: VitaminDSummary? = nil, loaded: Bool = true,
        _ preferences: HouseholdPreferences? = allPrefs
    ) -> Bool {
        TodayRules.isVitaminDLate(vitaminD, now: d(at), loaded: loaded, preferences: preferences)
    }

    // TS: 'is false at 13:59 Stockholm and true at 14:00, the default warning hour'
    @Test func flipsAt1400Stockholm() {
        #expect(!late("2026-07-15T11:59:00Z"))
        #expect(late("2026-07-15T12:00:00Z"))
    }

    // TS: 'is false once the dose is taken, even late at night'
    @Test func falseOnceTaken() {
        #expect(!late("2026-07-15T21:59:00Z", taken: dose()))
    }

    // TS: 'is false in the morning either way'
    @Test func falseInTheMorning() {
        #expect(!late("2026-07-15T06:00:00Z"))
        #expect(!late("2026-07-15T06:00:00Z", taken: dose()))
    }

    // TS: 'stays true when 14:00 Stockholm falls in the small hours of the next Auckland date'
    @Test func trueWhenAucklandIsPastMidnight() {
        #expect(late("2026-07-15T12:00:00Z"))
    }

    // TS: 'stays false when 14:00 Auckland is only the small hours in Stockholm'
    @Test func falseWhenOnlyAucklandIsAfternoon() {
        #expect(!late("2026-07-15T02:00:00Z"))
    }

    // TS: 'is correct at the boundary on both DST transition days'
    @Test func correctOnDSTDays() {
        #expect(!late("2026-03-28T12:59:00Z"))
        #expect(late("2026-03-28T13:00:00Z"))
        #expect(!late("2026-03-29T11:59:00Z"))
        #expect(late("2026-03-29T12:00:00Z"))
        #expect(!late("2026-10-24T11:59:00Z"))
        #expect(late("2026-10-24T12:00:00Z"))
        #expect(!late("2026-10-25T12:59:00Z"))
        #expect(late("2026-10-25T13:00:00Z"))
    }

    // TS: 'is false before the first fetch lands, however late the hour'
    @Test func falseBeforeTheFirstFetch() {
        #expect(!late("2026-07-15T12:00:00Z", loaded: false))
        #expect(!late("2026-07-15T21:59:00Z", loaded: false))
    }

    // TS: 'takes its boundary from the household's configured hour, not the old constant'
    @Test func usesTheConfiguredHour() {
        let evening = prefs { $0.vitaminDWarningHour = 18 }
        #expect(!late("2026-07-15T12:00:00Z", evening))
        #expect(!late("2026-07-15T15:59:00Z", evening))
        #expect(late("2026-07-15T16:00:00Z", evening))
    }

    // TS: 'warns all day at hour 0, and not at all when the switch is off'
    @Test func hourZeroAndTheSwitch() {
        #expect(late("2026-07-14T22:00:00Z", prefs { $0.vitaminDWarningHour = 0 }))
        #expect(!late("2026-07-15T21:00:00Z", prefs { $0.vitaminDWarningEnabled = false }))
    }

    // TS: 'is false when the household does not track vitamin D, switch notwithstanding'
    @Test func falseWhenUntracked() {
        #expect(
            !late(
                "2026-07-15T21:00:00Z",
                prefs {
                    $0.trackVitaminD = false
                    $0.vitaminDWarningEnabled = true
                }))
    }

    // TS: 'is false before preferences load, at any hour'
    @Test func falseBeforePreferencesLoad() {
        #expect(!late("2026-07-15T12:00:00Z", nil))
        #expect(!late("2026-07-15T21:59:00Z", nil))
    }
}

@Suite struct EnabledTileKindsTests {
    private let none = prefs {
        $0.trackSleep = false
        $0.trackFeed = false
        $0.trackDiaper = false
        $0.trackVitaminD = false
    }

    // TS: 'renders all four when everything is tracked'
    @Test func allFourWhenEverythingIsTracked() {
        #expect(TodayRules.enabledTileKinds(allPrefs, running: nothingRunning) == [.sleep, .feed, .diaper, .vitaminD])
    }

    // TS: 'drops exactly the untracked kinds, keeping the fixed order'
    @Test func dropsExactlyTheUntrackedKinds() {
        #expect(
            TodayRules.enabledTileKinds(prefs { $0.trackFeed = false }, running: nothingRunning) == [
                .sleep, .diaper, .vitaminD,
            ])
        #expect(
            TodayRules.enabledTileKinds(
                prefs {
                    $0.trackSleep = false
                    $0.trackVitaminD = false
                }, running: nothingRunning) == [.feed, .diaper])
    }

    // TS: 'returns nothing when the household tracks nothing'
    @Test func nothingWhenNothingIsTracked() {
        #expect(TodayRules.enabledTileKinds(none, running: nothingRunning).isEmpty)
    }

    // TS: 'keeps a running session's tile even when its kind is switched off'
    @Test func keepsARunningSessionsTile() {
        #expect(
            TodayRules.enabledTileKinds(prefs { $0.trackSleep = false }, running: .init(sleep: true, feed: false)) == [
                .sleep, .feed, .diaper, .vitaminD,
            ])
        #expect(
            TodayRules.enabledTileKinds(prefs { $0.trackFeed = false }, running: .init(sleep: false, feed: true)) == [
                .sleep, .feed, .diaper, .vitaminD,
            ])
    }

    // TS: 'drops the tile once the session it was protecting ends'
    @Test func dropsTheTileOnceTheSessionEnds() {
        let noSleep = prefs { $0.trackSleep = false }
        #expect(TodayRules.enabledTileKinds(noSleep, running: .init(sleep: true, feed: false)).contains(.sleep))
        #expect(!TodayRules.enabledTileKinds(noSleep, running: nothingRunning).contains(.sleep))
    }

    // TS: 'renders all four before preferences load'
    @Test func allFourBeforePreferencesLoad() {
        #expect(TodayRules.enabledTileKinds(nil, running: nothingRunning) == [.sleep, .feed, .diaper, .vitaminD])
    }
}

/// The quick-action bar's buttons (SWF-25 AC9): the tile rule, with feed split into breastfeed and
/// bottle.
@Suite struct QuickActionKindsTests {
    private let none = prefs {
        $0.trackSleep = false
        $0.trackFeed = false
        $0.trackDiaper = false
        $0.trackVitaminD = false
    }

    @Test func allFiveInTheBarsOrderWhenEverythingIsTracked() {
        #expect(
            TodayRules.quickActionKinds(allPrefs, running: nothingRunning) == [
                .sleep, .breastfeed, .bottle, .diaper, .vitaminD,
            ])
    }

    @Test func allFiveBeforePreferencesLoad() {
        #expect(
            TodayRules.quickActionKinds(nil, running: nothingRunning) == [
                .sleep, .breastfeed, .bottle, .diaper, .vitaminD,
            ])
    }

    @Test func feedOffDropsBreastfeedAndBottle() {
        #expect(
            TodayRules.quickActionKinds(prefs { $0.trackFeed = false }, running: nothingRunning) == [
                .sleep, .diaper, .vitaminD,
            ])
    }

    @Test func nothingTrackedHidesTheBar() {
        #expect(TodayRules.quickActionKinds(none, running: nothingRunning).isEmpty)
    }

    /// A running session keeps the button that opens its drawer; bottle has no session to reach.
    @Test func aRunningSessionKeepsItsButton() {
        #expect(TodayRules.quickActionKinds(none, running: .init(sleep: true, feed: false)) == [.sleep])
        #expect(
            TodayRules.quickActionKinds(prefs { $0.trackFeed = false }, running: .init(sleep: false, feed: true)) == [
                .sleep, .breastfeed, .diaper, .vitaminD,
            ])
    }
}

@Suite struct SummaryRowKindsTests {
    private func totals(_ change: (inout DailyTotals) -> Void = { _ in }) -> DailyTotals {
        var t = DailyTotals(sleepMinutes: 180, sleepCount: 2, breastfeedMinutes: 20, bottleMl: 90, feedCount: 3)
        change(&t)
        return t
    }

    private let someDiapers = DiaperCounts(total: 4, pee: 2, poop: 1, empty: 1)

    private func kinds(_ totals: DailyTotals, _ diapers: DiaperCounts, _ preferences: HouseholdPreferences?)
        -> [SummaryRowKind]
    {
        TodayRules.summaryRowKinds(totals, diaperCounts: diapers, preferences: preferences)
    }

    // TS: 'returns a row per tracked kind that has something logged today'
    @Test func aRowPerTrackedLoggedKind() {
        #expect(kinds(totals(), someDiapers, allPrefs) == [.sleep, .feed, .diapers])
    }

    // TS: 'omits an untracked kind even when it has totals'
    @Test func omitsAnUntrackedKind() {
        #expect(kinds(totals(), someDiapers, prefs { $0.trackDiaper = false }) == [.sleep, .feed])
        #expect(kinds(totals(), someDiapers, prefs { $0.trackSleep = false }) == [.feed, .diapers])
    }

    // TS: 'omits a tracked kind with nothing logged, as before'
    @Test func omitsATrackedKindWithNothingLogged() {
        #expect(kinds(totals { $0.sleepCount = 0 }, someDiapers, allPrefs) == [.feed, .diapers])
        #expect(kinds(totals(), .zero, allPrefs) == [.sleep, .feed])
    }

    // TS: 'returns nothing when the household tracks nothing — which drops the card entirely'
    @Test func nothingWhenNothingIsTracked() {
        let none = prefs {
            $0.trackSleep = false
            $0.trackFeed = false
            $0.trackDiaper = false
            $0.trackVitaminD = false
        }
        #expect(kinds(totals(), someDiapers, none).isEmpty)
    }

    // TS: 'makes no running-session exception — a tally strands nobody'
    @Test func noRunningSessionException() {
        #expect(!kinds(totals(), someDiapers, prefs { $0.trackSleep = false }).contains(.sleep))
    }

    // TS: 'returns every logged kind before preferences load'
    @Test func everyLoggedKindBeforePreferencesLoad() {
        #expect(kinds(totals(), someDiapers, nil) == [.sleep, .feed, .diapers])
    }
}

@Suite struct MissedVitaminDYesterdayTests {
    private func timelineEvent(_ change: (inout TimelineEvent) -> Void = { _ in }) -> TimelineEvent {
        var e = TimelineEvent(
            id: "y1", at: d("2026-07-30T20:00:00Z"), endedAt: d("2026-07-30T20:00:00Z"), detail: .bottle(amountMl: 90),
            loggedByInitial: "A", dayMinutes: nil)
        change(&e)
        return e
    }

    private func missed(
        _ events: [TimelineEvent], taken vitaminD: VitaminDSummary? = nil,
        _ preferences: HouseholdPreferences? = allPrefs
    ) -> Bool {
        TodayRules.missedVitaminDYesterday(
            vitaminD, yesterdayEvents: events, yesterdayDate: yesterday, preferences: preferences)
    }

    // TS: 'is true for a non-empty yesterday with no vitamin D entry'
    @Test func trueWithoutADose() {
        #expect(missed([timelineEvent()]))
    }

    // TS: 'is false when yesterday holds a vitamin D entry'
    @Test func falseWithADose() {
        #expect(
            !missed([
                timelineEvent(),
                timelineEvent {
                    $0.id = "y2"
                    $0.detail = .vitaminD(drops: 5)
                },
            ]))
    }

    // TS: 'ignores a session carried over into yesterday from the day before'
    @Test func ignoresACarriedOverSession() {
        let carriedOver = timelineEvent {
            $0.at = d("2026-07-29T20:00:00Z")
            $0.endedAt = d("2026-07-30T04:00:00Z")
            $0.detail = .sleep(durationMinutes: 480)
            $0.dayMinutes = 360
        }
        #expect(!missed([carriedOver]))
        #expect(missed([carriedOver, timelineEvent()]))
    }

    // TS: 'is false when yesterday is empty — the first-day-of-use guard'
    @Test func falseForAnEmptyYesterday() {
        #expect(!missed([]))
    }

    // TS: 'is false whenever today's dose is taken, regardless of yesterday'
    @Test func falseWhenTodaysDoseIsTaken() {
        #expect(!missed([timelineEvent()], taken: dose()))
        #expect(!missed([], taken: dose()))
    }

    // TS: 'is silenced by the warning switch and by vitamin D tracking being off'
    @Test func silencedByTheSwitchAndTracking() {
        #expect(!missed([timelineEvent()], prefs { $0.vitaminDWarningEnabled = false }))
        #expect(!missed([timelineEvent()], prefs { $0.trackVitaminD = false }))
    }

    // TS: 'is false before preferences load'
    @Test func falseBeforePreferencesLoad() {
        #expect(!missed([timelineEvent()], nil))
    }
}

@Suite struct GroupTimelineEventsTests {
    private func sleep(_ id: String, _ start: String, _ end: String?, _ minutes: Int) -> TimelineEvent {
        TimelineEvent(
            id: id, at: d("2026-07-30T\(start):00Z"), endedAt: end.map { d("2026-07-30T\($0):00Z") },
            detail: .sleep(durationMinutes: minutes), loggedByInitial: "A", dayMinutes: minutes)
    }

    private func kinds(_ items: [TimelineItem]) -> [String] {
        items.map { if case .event = $0 { "event" } else { "sleepGroup" } }
    }

    // TS: 'groups sleeps less than 15 minutes apart and counts only real sleep time'
    @Test func groupsCloseSleeps() throws {
        let items = TodayRules.groupTimelineEvents([sleep("b", "15:25", "15:40", 15), sleep("a", "15:00", "15:15", 15)])
        #expect(items.count == 1)
        guard case .sleepGroup(let group) = try #require(items.first) else {
            Issue.record("expected a group")
            return
        }
        #expect(group.at == d("2026-07-30T15:00:00Z"))
        #expect(group.endedAt == d("2026-07-30T15:40:00Z"))
        #expect(group.totalMinutes == 30)
        #expect(group.events.map(\.id) == ["b", "a"])
        #expect(group.id == "b")
    }

    // TS: 'keeps sleeps 15 minutes or more apart separate'
    @Test func keepsDistantSleepsSeparate() {
        #expect(
            kinds(TodayRules.groupTimelineEvents([sleep("b", "15:30", "15:40", 10), sleep("a", "15:00", "15:15", 15)]))
                == ["event", "event"])
    }

    // TS: 'splits at any other event between two sleeps'
    @Test func splitsAtAnotherEvent() {
        let diaper = TimelineEvent(
            id: "d", at: d("2026-07-30T15:20:00Z"), endedAt: d("2026-07-30T15:20:00Z"),
            detail: .diaper(.pee, size: nil), loggedByInitial: "A", dayMinutes: nil)
        #expect(
            kinds(
                TodayRules.groupTimelineEvents([
                    sleep("b", "15:25", "15:40", 15), diaper, sleep("a", "15:00", "15:15", 15),
                ])) == ["event", "event", "event"])
    }

    // TS: 'still groups the back-to-back sleeps on either side of another event'
    @Test func stillGroupsAroundAnotherEvent() {
        let feed = TimelineEvent(
            id: "f", at: d("2026-07-30T14:50:00Z"), endedAt: d("2026-07-30T14:55:00Z"), detail: .bottle(amountMl: 60),
            loggedByInitial: "A", dayMinutes: nil)
        let items = TodayRules.groupTimelineEvents([
            sleep("b", "15:25", "15:40", 15), sleep("a", "15:00", "15:15", 15), feed, sleep("z", "14:00", "14:45", 45),
        ])
        #expect(kinds(items) == ["sleepGroup", "event", "event"])
    }

    // TS: 'does not change daily totals'
    @Test func doesNotChangeDailyTotals() {
        let events = [sleep("b", "15:25", "15:40", 15), sleep("a", "15:00", "15:15", 15)]
        #expect(TodayRules.buildDailyTotals(events, now: fetchedAt, fetchedAt: fetchedAt).sleepMinutes == 30)
    }
}

@Suite struct PartialDayMinutesTests {
    /// 22:00 → 06:00 Stockholm across the 07-30/07-31 midnight.
    private let overnight = TimelineEvent(
        id: "e1", at: d("2026-07-30T20:00:00Z"), endedAt: d("2026-07-31T04:00:00Z"),
        detail: .sleep(durationMinutes: 480), loggedByInitial: "A", dayMinutes: 360)

    // TS: 'gives each day its share of a session crossing midnight'
    @Test func eachDayGetsItsShare() {
        #expect(TodayRules.partialDayMinutes(overnight, date: "2026-07-31") == 360)
        var yesterdayCopy = overnight
        yesterdayCopy.dayMinutes = 120
        #expect(TodayRules.partialDayMinutes(yesterdayCopy, date: "2026-07-30") == 120)
    }

    // TS: 'is null for a session inside the day'
    @Test func nilInsideTheDay() {
        let nap = TimelineEvent(
            id: "e1", at: d("2026-07-31T10:00:00Z"), endedAt: d("2026-07-31T11:00:00Z"),
            detail: .sleep(durationMinutes: 60), loggedByInitial: "A", dayMinutes: 60)
        #expect(TodayRules.partialDayMinutes(nap, date: "2026-07-31") == nil)
    }

    // TS: 'is null for a running session'
    @Test func nilWhileRunning() {
        var running = overnight
        running.endedAt = nil
        #expect(TodayRules.partialDayMinutes(running, date: "2026-07-31") == nil)
    }
}

// Not in the TS file (Timeline.svelte's day markers use them); pinned here because the day markers
// depend on them.
@Suite struct DayMarkerTests {
    @Test func startedBeforeUsesTheStockholmDate() {
        // 23:30 Stockholm on 07-30 is 21:30Z.
        #expect(TodayRules.startedBefore(d("2026-07-30T21:30:00Z"), date: "2026-07-31"))
        // 00:30 Stockholm on 07-31 is still 07-30 in UTC.
        #expect(!TodayRules.startedBefore(d("2026-07-30T22:30:00Z"), date: "2026-07-31"))
    }

    @Test func endedAfterNeedsAnEndOnALaterDay() {
        #expect(
            TodayRules.endedAfter(at: d("2026-07-30T20:00:00Z"), endedAt: d("2026-07-31T04:00:00Z"), date: "2026-07-30")
        )
        #expect(
            !TodayRules.endedAfter(
                at: d("2026-07-30T20:00:00Z"), endedAt: d("2026-07-31T04:00:00Z"), date: "2026-07-31"))
        #expect(!TodayRules.endedAfter(at: d("2026-07-30T20:00:00Z"), endedAt: nil, date: "2026-07-30"))
    }
}
