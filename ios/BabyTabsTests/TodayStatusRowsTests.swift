import BabyTabsCore
import Foundation
import Testing

@testable import BabyTabs

// Today's status block (SWF-57), Sleep card (SWF-78) and timeline rows, in words (SWF-174).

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
        id: id, at: d(at), endedAt: endedAt.map(d) ?? d(at), detail: detail, loggedByInitial: "A")
}

private let today = try! BabyDay("2026-07-31")

private func model(_ change: (inout TodayViewModel) -> Void = { _ in }) -> TodayViewModel {
    var m = TodayViewModel(diaperCounts: .zero, events: [], fetchedAt: now, day: today)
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
            m, preferences: preferences, isToday: isToday, now: now, nightWindow: .default, vitaminDLate: late,
            missedVitaminDYesterday: missed
        )
    }

    @Test func oneRowPerKindWithStatusAndTotal() {
        #expect(
            rows(busyDay) == [
                StatusRow(
                    kind: .feed, title: "Fed 48 min ago", detail: "Breast, left 12 min, right 8 min",
                    total: TileStatus(value: "2 feeds", meta: "120 ml, 20 min"), icon: .breastfeed),
                StatusRow(
                    kind: .diaper, title: "Changed 2h ago", detail: "Poop, large",
                    total: TileStatus(value: "2 changes", meta: "1 pee, 1 poop"), icon: .diaper),
                StatusRow(kind: .vitaminD, title: "Vitamin D", detail: "Given 08:30 by Ada", icon: .vitaminD),
            ])
    }

    @Test func swedish() {
        let swedish = rows(busyDay, format: sv)
        #expect(swedish.map(\.title) == ["Åt för 48 min sedan", "Bytt för 2 h sedan", "D-vitamin"])
        #expect(
            swedish.map(\.detail) == ["Amning, vänster 12 min, höger 8 min", "Bajs, stor", "Given 08:30 av Ada"])
        #expect(
            swedish.map(\.total) == [
                TileStatus(value: "2 matningar", meta: "120 ml, 20 min"),
                TileStatus(value: "2 byten", meta: "1 kiss, 1 bajs"), nil,
            ])
    }

    /// SWF-187 AC8, 11: at 03:00 the second line is what it is by day, and the dose is the new day's.
    @Test func atNightTheRowsReadAsByDay() {
        let night = model {
            $0 = busyDay
            $0.day = try! BabyDay("2026-08-01")
            $0.diaperCounts = DiaperCounts(total: 4, pee: 3, poop: 1, empty: 0)
            $0.events = [
                event("b1", "2026-07-31T22:20:00Z", .bottle(amountMl: 120)),
                event(
                    "f1", "2026-08-01T00:10:00Z", .breastfeed(durationMinutes: 18, leftMinutes: 18, rightMinutes: 0),
                    endedAt: "2026-08-01T00:28:00Z"),
            ]
            $0.vitaminD = nil
        }
        func rows(_ format: TodayFormat) -> [StatusRow] {
            format.statusRows(
                night, preferences: allPrefs, isToday: true, now: d("2026-08-01T01:00:00Z"), nightWindow: .default)
        }
        #expect(rows(en)[0].total == TileStatus(value: "2 feeds", meta: "120 ml, 18 min"))
        #expect(rows(en)[1].total == TileStatus(value: "4 changes", meta: "3 pee, 1 poop"))
        #expect(rows(en)[2].detail == "Not given yet today")
        #expect(rows(sv)[0].total == TileStatus(value: "2 matningar", meta: "120 ml, 18 min"))
        #expect(rows(sv)[1].total == TileStatus(value: "4 byten", meta: "3 kiss, 1 bajs"))
        #expect(rows(sv)[2].detail == "Inte given idag än")
    }

    /// AC12: no two rows read the same.
    @Test func nothingLoggedNamesEachKind() {
        #expect(
            rows(model()) == [
                StatusRow(kind: .feed, title: "Feed", detail: "Nothing logged yet", icon: .bottle),
                StatusRow(kind: .diaper, title: "Diaper", detail: "Nothing logged yet", icon: .diaper),
                StatusRow(kind: .vitaminD, title: "Vitamin D", detail: "Not given yet today", icon: .vitaminD),
            ])
    }

    @Test func aRunningBreastfeedFillsItsRow() {
        let feeding = model {
            $0.activeBreastfeed = ActiveBreastfeed(
                currentSide: .left, currentSideStartedAt: d("2026-07-31T11:48:00Z"), isPaused: false)
        }
        #expect(
            rows(feeding)[0]
                == StatusRow(
                    kind: .feed, title: "Feeding now", detail: "Left, 12 min", icon: .breastfeed, running: true))
        let paused = model {
            $0.activeBreastfeed = ActiveBreastfeed(currentSide: .right, currentSideStartedAt: nil, isPaused: true)
        }
        #expect(
            rows(paused)[0]
                == StatusRow(kind: .feed, title: "Feeding paused", detail: "Right", icon: .breastfeed, running: true))
    }

    @Test func aBottleLastShowsTheBottleIcon() {
        let bottle = model { $0.lastFeed = LastFeed(detail: .bottle(amountMl: 90), at: d("2026-07-31T11:00:00Z")) }
        #expect(rows(bottle)[0].icon == .bottle)
        #expect(rows(bottle)[0].title == "Fed 1h ago")
        #expect(rows(bottle)[0].detail == "Bottle, 90 ml")
    }

    @Test func lateVitaminDWarnsAndNotesYesterday() {
        #expect(
            rows(model(), late: true, missed: true)[2]
                == StatusRow(
                    kind: .vitaminD, title: "Vitamin D", detail: "Not given yet today, missed yesterday",
                    icon: .vitaminD, warning: true))
        // A dose given clears the warning, however late.
        #expect(!rows(busyDay, late: true)[2].warning)
    }

    @Test func untrackedKindsHaveNoRowAndNoTotal() {
        var noFeed = allPrefs
        noFeed.trackFeed = false
        noFeed.trackVitaminD = false
        #expect(rows(busyDay, noFeed).map(\.kind) == [.diaper])
    }

    @Test func todayHasNoSleepRowTheCardHasIt() {
        let asleep = model { $0.runningSleepStartedAt = d("2026-07-31T11:30:00Z") }
        #expect(!rows(asleep).contains { $0.kind == .sleep })
        #expect(!rows(busyDay).contains { $0.kind == .sleep })
    }

    @Test func aPastDayShowsOnlyTotals() {
        #expect(
            rows(busyDay, isToday: false) == [
                StatusRow(
                    kind: .sleep, title: "Sleep", total: TileStatus(value: "1h 10m", meta: "1 nap"), icon: .sleep),
                StatusRow(
                    kind: .feed, title: "Feed", total: TileStatus(value: "2 feeds", meta: "120 ml, 20 min"),
                    icon: .breastfeed),
                StatusRow(
                    kind: .diaper, title: "Diaper", total: TileStatus(value: "2 changes", meta: "1 pee, 1 poop"),
                    icon: .diaper),
            ])
        #expect(rows(busyDay, isToday: false, format: sv).map(\.title) == ["Sömn", "Mat", "Blöja"])
        // Nothing that day: no rows; a running sleep (today's) doesn't reach back.
        #expect(rows(model { $0.runningSleepStartedAt = now }, isToday: false).isEmpty)
    }
}

// The timeline's rows (SWF-174 AC14–18).
@Suite struct TimelineRowsTests {
    private func rows(
        _ events: [TimelineEvent], format: TodayFormat = en, at time: Date = now, active: ActiveBreastfeed? = nil,
        predicted: SleepPredictionState? = nil, window: NightWindow = .default
    ) -> [TimelineRow] {
        let m = model {
            $0.events = events
            $0.activeBreastfeed = active
        }
        return format.timelineRows(m, now: time, today: "2026-07-31", predicted: predicted, nightWindow: window)
    }

    private func running(_ id: String, _ at: String, _ detail: EventDetail) -> TimelineEvent {
        TimelineEvent(id: id, at: d(at), endedAt: nil, detail: detail, loggedByInitial: "A")
    }

    private func sleep(_ id: String, _ from: String, _ to: String, kind: SleepKind? = nil) -> TimelineEvent {
        let (start, end) = (d(from), d(to))
        return TimelineEvent(
            id: id, at: start, endedAt: end,
            detail: .sleep(durationMinutes: Int(end.timeIntervalSince(start) / 60)), loggedByInitial: "A",
            sleepKind: kind)
    }

    @Test func everyRowStartsWithWhatHappened() {
        let events = [
            event("p", "2026-07-31T11:40:00Z", .diaper(.both, size: .large)),
            event("b", "2026-07-31T11:15:00Z", .bottle(amountMl: 120)),
            event("v", "2026-07-31T10:00:00Z", .vitaminD(drops: 5)),
            event(
                "one", "2026-07-31T09:30:00Z", .breastfeed(durationMinutes: 12, leftMinutes: 0, rightMinutes: 12),
                endedAt: "2026-07-31T09:42:00Z"),
            event(
                "two", "2026-07-31T09:00:00Z", .breastfeed(durationMinutes: 18, leftMinutes: 10, rightMinutes: 8),
                endedAt: "2026-07-31T09:18:00Z"),
            sleep("nap", "2026-07-31T07:00:00Z", "2026-07-31T08:15:00Z"),
            sleep("night", "2026-07-30T17:30:00Z", "2026-07-31T04:30:00Z"),
        ]
        let english = rows(events)
        #expect(
            english.map(\.text) == [
                "Diaper, pee and poop, large", "Bottle, 120 ml", "Vitamin D, 5 drops", "Breast, right 12 min",
                "Breast, 18 min", "Nap, 1h 15m", "Night sleep, 6h 30m",
            ])
        #expect(
            english.map(\.subline) == [
                nil, nil, nil, "until 11:42", "left 10 min, right 8 min · until 11:18", "until 10:15",
                "prev. day · until 06:30",
            ])
        #expect(english.map(\.isNight) == [false, false, false, false, false, false, true])
        #expect(english.map(\.time) == ["13:40", "13:15", "12:00", "11:30", "11:00", "09:00", "19:30"])
        #expect(english.allSatisfy { $0.initial == "A" && !$0.isRunning && $0.parts.isEmpty })
        let swedish = rows(events, format: sv)
        #expect(
            swedish.map(\.text) == [
                "Blöja, kiss och bajs, stor", "Flaska, 120 ml", "D-vitamin, 5 droppar", "Amning, höger 12 min",
                "Amning, 18 min", "Tupplur, 1 h 15 min", "Nattsömn, 6 h 30 min",
            ])
        #expect(swedish[4].subline?.hasPrefix("vänster 10 min, höger 8 min · ") == true)
    }

    /// AC15: a running row counts up, so its value (what `TimelineList` compares) changes each minute.
    @Test func runningRowsCountUp() {
        let nap = [running("s", "2026-07-31T11:20:00Z", .sleep(durationMinutes: 3))]
        #expect(rows(nap)[0].text == "Nap, 40 min so far")
        #expect(rows(nap)[0].isRunning)
        #expect(rows(nap, format: sv)[0].text == "Tupplur, 40 min hittills")
        let later = now.addingTimeInterval(60)
        #expect(rows(nap, at: later)[0].text == "Nap, 41 min so far")
        #expect(rows(nap, at: later) != rows(nap))
        #expect(rows(nap, predicted: .nightSleep)[0].text == "Night sleep, 40 min so far")
        #expect(rows(nap, predicted: .nightSleep)[0].isNight)
    }

    @Test func aRunningBreastfeedCountsItsOpenSide() {
        let feed = [
            running("f", "2026-07-31T11:35:00Z", .breastfeed(durationMinutes: 10, leftMinutes: 10, rightMinutes: 0))
        ]
        let right = ActiveBreastfeed(
            eventId: "f", currentSide: .right, currentSideStartedAt: d("2026-07-31T11:52:00Z"), isPaused: false,
            leftMinutes: 10)
        #expect(rows(feed, active: right)[0].text == "Breast, 18 min so far")
        #expect(rows(feed, active: right)[0].subline == "left 10 min, right 8 min")
        let paused = ActiveBreastfeed(eventId: "f", currentSide: .left, isPaused: true, leftMinutes: 10)
        #expect(rows(feed, active: paused)[0].text == "Breast, left 10 min so far")
        #expect(rows(feed, format: sv, active: paused)[0].text == "Amning, vänster 10 min hittills")
    }

    // SWF-208: just after a switch the new side rounds to 0 min, but the row still names it.
    @Test(arguments: [
        (BreastSide.left, "left 0 min, right 13 min", "vänster 0 min, höger 13 min"),
        (.right, "left 13 min, right 0 min", "vänster 13 min, höger 0 min"),
    ])
    func aRunningBreastfeedNamesBothSidesFromTheSwitch(side: BreastSide, english: String, swedish: String) {
        let (left, right) = side == .left ? (0, 13) : (13, 0)
        let feed = [
            running(
                "f", "2026-07-31T11:46:50Z",
                .breastfeed(durationMinutes: 13, leftMinutes: left, rightMinutes: right))
        ]
        let open = ActiveBreastfeed(
            eventId: "f", currentSide: side, currentSideStartedAt: now.addingTimeInterval(-10), isPaused: false,
            leftMinutes: left, rightMinutes: right)
        let paused = ActiveBreastfeed(
            eventId: "f", currentSide: side, isPaused: true, leftMinutes: left, rightMinutes: right)
        for active in [open, paused] {
            #expect(rows(feed, active: active)[0].text == "Breast, 13 min so far")
            #expect(rows(feed, active: active)[0].subline == english)
            #expect(rows(feed, format: sv, active: active)[0].text == "Amning, 13 min hittills")
            #expect(rows(feed, format: sv, active: active)[0].subline == swedish)
        }
    }

    @Test func aBreastfeedOnOneSideNamesOnlyThatSide() {
        let feed = [
            running("f", "2026-07-31T11:50:00Z", .breastfeed(durationMinutes: 0, leftMinutes: 0, rightMinutes: 0))
        ]
        func left(since start: Date) -> ActiveBreastfeed {
            ActiveBreastfeed(eventId: "f", currentSide: .left, currentSideStartedAt: start, isPaused: false)
        }
        let tenMinutes = rows(feed, active: left(since: now.addingTimeInterval(-600)))[0]
        #expect(tenMinutes.text == "Breast, left 10 min so far")
        #expect(tenMinutes.subline == nil)
        let justStarted = rows(feed, active: left(since: now.addingTimeInterval(-10)))[0]
        #expect(justStarted.text == "Breast, 0 min so far")
        #expect(justStarted.subline == nil)
        // Finished: a side that rounds to 0 min stays left out, also while another feed runs.
        let finished = event(
            "done", "2026-07-31T09:30:00Z", .breastfeed(durationMinutes: 13, leftMinutes: 0, rightMinutes: 13),
            endedAt: "2026-07-31T09:43:00Z")
        let done = rows([finished], active: left(since: now))[0]
        #expect(done.text == "Breast, right 13 min")
        #expect(done.subline == "until 11:43")
    }

    /// AC16.
    @Test func groupsSayWhatTheyHoldAndInHowManyParts() {
        let nights = [
            sleep("n2", "2026-07-30T22:40:00Z", "2026-07-31T04:20:00Z"),
            sleep("n1", "2026-07-30T17:30:00Z", "2026-07-30T22:30:00Z"),
        ]
        let night = rows(nights)
        #expect(night.map(\.text) == ["Night sleep, 6h 10m in 2 parts"])
        #expect(night[0].isNight && night[0].initial == nil && night[0].time == "19:30")
        #expect(night[0].parts.map(\.text) == ["Night sleep, 5h 40m", "Night sleep, 30 min"])
        #expect(rows(nights, format: sv)[0].text == "Nattsömn, 6 h 10 min i 2 delar")

        let mixed = [
            sleep("s2", "2026-07-31T01:40:00Z", "2026-07-31T11:20:00Z"),
            sleep("s1", "2026-07-31T00:30:00Z", "2026-07-31T01:30:00Z", kind: .nap),
        ]
        #expect(rows(mixed)[0].text == "Sleep, 10h 40m in 2 parts")
        #expect(!rows(mixed)[0].isNight)
        #expect(rows(mixed)[0].parts.map(\.text) == ["Night sleep, 9h 40m", "Nap, 1h"])
        #expect(rows(mixed, format: sv)[0].text == "Sömn, 10 h 40 min i 2 delar")

        // A running part keeps the group counting.
        let going = [
            running("g2", "2026-07-31T11:30:00Z", .sleep(durationMinutes: 0)),
            sleep("g1", "2026-07-31T11:00:00Z", "2026-07-31T11:20:00Z"),
        ]
        #expect(rows(going)[0].text == "Nap, 50 min in 2 parts")
        #expect(rows(going)[0].parts.map(\.text) == ["Nap, 30 min so far", "Nap, 20 min"])
        #expect(rows(going, at: now.addingTimeInterval(60))[0].text == "Nap, 51 min in 2 parts")
    }

    /// AC18: marked by hand, or by a changed night window, which also redraws the list.
    @Test func nightOrNapFollowsTheMarkAndTheWindow() throws {
        let marked = [
            sleep("nap", "2026-07-30T22:30:00Z", "2026-07-30T23:30:00Z", kind: .nap),
            sleep("night", "2026-07-31T10:00:00Z", "2026-07-31T11:00:00Z", kind: .night),
        ]
        #expect(rows(marked).map(\.text) == ["Nap, 1h", "Night sleep, 1h"])
        let evening = [sleep("s", "2026-07-31T18:00:00Z", "2026-07-31T19:00:00Z")]  // 20:00–21:00
        let early = try #require(NightWindow(startMinute: 19 * 60, endMinute: 6 * 60))
        #expect(rows(evening)[0].text == "Nap, 1h")
        #expect(rows(evening, window: early)[0].text == "Night sleep, 1h")
        #expect(rows(evening, window: early) != rows(evening))
    }
}

// SWF-196: a running button's label in the bar.
@Suite struct RunningLabelTests {
    private func asleep(since start: String) -> TodayViewModel { model { $0.runningSleepStartedAt = d(start) } }

    private func feeding(
        _ side: BreastSide = .left, since start: String?, left: Int = 0, right: Int = 0
    ) -> TodayViewModel {
        model {
            $0.activeBreastfeed = ActiveBreastfeed(
                eventId: "f", currentSide: side, currentSideStartedAt: start.map(d), isPaused: start == nil,
                leftMinutes: left, rightMinutes: right)
            $0.events = [
                TimelineEvent(
                    id: "f", at: d("2026-07-31T11:00:00Z"), endedAt: nil,
                    detail: .breastfeed(durationMinutes: left + right, leftMinutes: left, rightMinutes: right),
                    loggedByInitial: "A")
            ]
        }
    }

    @Test func aSleepShowsItsTime() {
        let nap = asleep(since: "2026-07-31T11:20:00Z")
        #expect(en.runningLabel(.sleep, nap, now: now) == "40 min")
        #expect(en.runningLabel(.sleep, nap, now: now.addingTimeInterval(60)) == "41 min")
        #expect(en.runningLabel(.sleep, asleep(since: "2026-07-31T11:59:40Z"), now: now) == "0 min")
        // Today's `now` can be behind a sleep started since its last minute.
        #expect(en.runningLabel(.sleep, asleep(since: "2026-07-31T12:00:50Z"), now: now) == "0 min")
        let long = asleep(since: "2026-07-31T09:50:00Z")
        #expect(en.runningLabel(.sleep, long, now: now) == "2h 10m")
        #expect(sv.runningLabel(.sleep, long, now: now) == "2 h 10 min")
    }

    /// Across midnight the whole sleep counts, as on the Sleep card.
    @Test func aNightSleepCountsFromYesterday() {
        #expect(en.runningLabel(.sleep, asleep(since: "2026-07-30T18:00:00Z"), now: now) == "18h")
    }

    @Test func aFeedShowsBothSidesTogetherAsItsTimelineRowDoes() {
        let one = feeding(since: "2026-07-31T11:48:00Z")
        #expect(en.runningLabel(.feed, one, now: now) == "12 min")
        let both = feeding(.right, since: "2026-07-31T11:52:00Z", left: 10)
        #expect(en.runningLabel(.feed, both, now: now) == "18 min")
        #expect(sv.runningLabel(.feed, both, now: now) == "18 min")
        let row = en.timelineRows(both, now: now, today: "2026-07-31", predicted: nil, nightWindow: .default)
        #expect(row.map(\.text) == ["Breast, 18 min so far"])
        #expect(en.runningLabel(.feed, feeding(since: "2026-07-31T11:59:40Z"), now: now) == "0 min")
        let long = feeding(.right, since: "2026-07-31T11:20:00Z", left: 25)
        #expect(en.runningLabel(.feed, long, now: now) == "1h 05m")
        #expect(sv.runningLabel(.feed, long, now: now) == "1 h 05 min")
    }

    @Test func aPausedFeedStandsStill() {
        let paused = feeding(since: nil, left: 10, right: 4)
        #expect(en.runningLabel(.feed, paused, now: now) == "14 min")
        #expect(en.runningLabel(.feed, paused, now: now.addingTimeInterval(600)) == "14 min")
    }

    @Test func nothingRunningHasNoLabel() {
        for kind in TrackedKind.allCases { #expect(en.runningLabel(kind, busyDay, now: now) == nil) }
    }
}

// SWF-78: the Sleep card's copy.
@Suite struct SleepCardFormatTests {
    private func at(_ hhmm: String, day: String = "2026-07-31") -> Date {
        let p = hhmm.split(separator: ":").compactMap { Int($0) }
        var c = Calendar(identifier: .gregorian)
        c.timeZone = AppTimeZone.current
        let base = try! AppTimeZone.dayRange(day, in: AppTimeZone.current).start
        return c.date(byAdding: .minute, value: p[0] * 60 + p[1], to: base)!
    }

    private func track(
        _ target: SleepTrackTarget, asleep: Bool, start: String, now: String, from: String, to: String,
        point: String? = nil
    ) -> SleepTrack {
        SleepTrack(
            start: at(start), now: at(now), windowStart: at(from), windowEnd: at(to), point: point.map { at($0) },
            target: target, asleep: asleep)
    }

    /// Each column on one line, in English and Swedish.
    private func columns(_ track: SleepTrack) -> [[String]] {
        [en, sv].map { format in
            format.sleepColumns(
                runningSince: track.asleep ? track.start : nil, awakeSince: track.asleep ? nil : track.start,
                track: track, now: track.now
            ).map { "\($0.label) · \($0.value) · \($0.detail)" }
        }
    }

    @Test(arguments: [
        ("12:00", "in about 35 min", "om cirka 35 min", "1h 45m", "1 h 45 min"),
        ("12:01", "in about 35 min", "om cirka 35 min", "1h 46m", "1 h 46 min"),
        ("12:34", "in about 5 min", "om cirka 5 min", "2h 19m", "2 h 19 min"),
        ("12:35", "a good time now", "passar bra nu", "2h 20m", "2 h 20 min"),
        ("12:55", "a good time now", "passar bra nu", "2h 40m", "2 h 40 min"),
        ("12:56", "still a good time", "passar fortfarande bra", "2h 41m", "2 h 41 min"),
        ("13:55", "still a good time", "passar fortfarande bra", "3h 40m", "3 h 40 min"),
    ])
    func awakeBeforeInAndAfterTheWindow(
        now: String, english: String, swedish: String, awake: String, vaken: String
    ) {
        let nap = track(.nap, asleep: false, start: "10:15", now: now, from: "12:35", to: "12:55")
        #expect(
            columns(nap) == [
                ["Next nap · 12:35–12:55 · \(english)", "Awake · \(awake) · since 10:15"],
                ["Nästa tupplur · 12:35–12:55 · \(swedish)", "Vaken · \(vaken) · sedan 10:15"],
            ])
        let bed = track(.bedtime, asleep: false, start: "10:15", now: now, from: "12:35", to: "12:55")
        #expect(columns(bed)[0][0] == "Bedtime · 12:35–12:55 · \(english)")
        #expect(columns(bed)[1][0] == "Läggdags · 12:35–12:55 · \(swedish)")
    }

    @Test func awakeDuringTheNightAimsAtTheMorning() {
        let waking = track(
            .wake, asleep: false, start: "02:50", now: "03:00", from: "06:00", to: "07:00", point: "06:30")
        #expect(
            columns(waking) == [
                ["Morning wake · 06:30 · in about 3h 30m", "Awake · 10 min · since 02:50"],
                ["Morgonuppvaknande · 06:30 · om cirka 3 h 30 min", "Vaken · 10 min · sedan 02:50"],
            ])
    }

    /// One wake time, the prediction's best, whatever the window around it.
    @Test(arguments: [
        ("13:20", "in about 35 min", "om cirka 35 min"), ("13:54", "in about 5 min", "om cirka 5 min"),
        ("13:55", "any time now", "när som helst"), ("15:00", "any time now", "när som helst"),
    ])
    func asleep(now: String, english: String, swedish: String) {
        let nap = track(.wake, asleep: true, start: "12:40", now: now, from: "13:40", to: "14:10", point: "13:55")
        let both = columns(nap)
        #expect(both[0][1] == "Usually wakes · 13:55 · \(english)")
        #expect(both[1][1] == "Brukar vakna · 13:55 · \(swedish)")
        if now == "13:20" {
            #expect(both[0][0] == "Asleep · 40 min · since 12:40")
            #expect(both[1][0] == "Sover · 40 min · sedan 12:40")
        }
    }

    @Test func withoutAPredictionOnlyTheStretch() {
        #expect(
            en.sleepColumns(runningSince: nil, awakeSince: at("10:15"), track: nil, now: at("12:00"))
                == [SleepColumn(label: "Awake", value: "1h 45m", detail: "since 10:15")])
        #expect(
            sv.sleepColumns(runningSince: at("12:40"), awakeSince: nil, track: nil, now: at("13:20"))
                == [SleepColumn(label: "Sover", value: "40 min", detail: "sedan 12:40")])
        // The first day has its own card.
        #expect(en.sleepColumns(runningSince: nil, awakeSince: nil, track: nil, now: now).isEmpty)
    }

    /// Purple marks only the next sleep.
    @Test func onlyTheNextSleepIsInTheSleepColor() {
        func marks(_ track: SleepTrack) -> [Bool] {
            en.sleepColumns(
                runningSince: track.asleep ? track.start : nil, awakeSince: track.asleep ? nil : track.start,
                track: track, now: track.now
            ).map(\.isNextSleep)
        }
        for target in [SleepTrackTarget.nap, .bedtime] {
            #expect(
                marks(track(target, asleep: false, start: "10:15", now: "12:00", from: "12:35", to: "12:55"))
                    == [true, false])
        }
        for asleep in [true, false] {
            #expect(
                marks(track(.wake, asleep: asleep, start: "01:00", now: "02:00", from: "06:00", to: "07:00"))
                    == [false, false])
        }
    }

    private func rows(_ stats: [SleepStat]) -> [String] { stats.map { "\($0.label) \($0.value)" } }

    @Test func statsShowNightNapsAndToday() {
        // SWF-187 AC1: 19:30–06:30 and a nap 09:00–10:15.
        let totals = DailyTotals(sleepMinutes: 465, sleepCount: 2, nightMinutes: 390, napMinutes: 75, napCount: 1)
        #expect(rows(en.sleepStats(totals)) == ["Night 6h 30m", "1 nap 1h 15m", "Today 7h 45m"])
        #expect(rows(sv.sleepStats(totals)) == ["Natt 6 h 30 min", "1 tupplur 1 h 15 min", "Idag 7 h 45 min"])
        #expect(en.sleepStats(totals).map(\.kind.rawValue) == ["Night", "Naps", "Total"])
        let nightOnly = DailyTotals(sleepMinutes: 90, sleepCount: 1, nightMinutes: 90)
        #expect(rows(en.sleepStats(nightOnly)) == ["Night 1h 30m", "0 naps —", "Today 1h 30m"])
        #expect(rows(sv.sleepStats(nightOnly)) == ["Natt 1 h 30 min", "0 tupplurar —", "Idag 1 h 30 min"])
        // AC4: no night logged.
        let napsOnly = DailyTotals(sleepMinutes: 75, sleepCount: 1, napMinutes: 75, napCount: 1)
        #expect(rows(en.sleepStats(napsOnly)) == ["Night —", "1 nap 1h 15m", "Today 1h 15m"])
        #expect(rows(sv.sleepStats(napsOnly)) == ["Natt —", "1 tupplur 1 h 15 min", "Idag 1 h 15 min"])
    }

    @Test func aRunningSleepTicksInTheStatsAndNoTotalsHideThem() {
        let asleep = model {
            $0.runningSleepStartedAt = d("2026-07-31T11:30:00Z")
            $0.events = [
                TimelineEvent(
                    id: "s1", at: d("2026-07-31T11:30:00Z"), endedAt: nil, detail: .sleep(durationMinutes: 20),
                    loggedByInitial: "A")
            ]
            $0.fetchedAt = d("2026-07-31T11:50:00Z")
        }
        #expect(
            en.sleepCardStats(asleep, preferences: allPrefs, now: now, nightWindow: .default)?.map(\.value)
                == ["—", "30 min", "30 min"])
        var noSleep = allPrefs
        noSleep.trackSleep = false
        #expect(en.sleepCardStats(asleep, preferences: noSleep, now: now, nightWindow: .default) == nil)
        #expect(en.sleepCardStats(model(), preferences: allPrefs, now: now, nightWindow: .default) == nil)
        // SWF-85 F2: predicted night sleep moves the running sleep from Naps to Night.
        let night = en.sleepCardStats(
            asleep, preferences: allPrefs, now: now, nightWindow: .default, predicted: .nightSleep)
        #expect(night?.map(\.value) == ["30 min", "—", "30 min"])
    }
}
