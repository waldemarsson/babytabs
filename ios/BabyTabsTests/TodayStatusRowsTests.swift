import BabyTabsCore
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
        id: id, at: d(at), endedAt: endedAt.map(d) ?? d(at), detail: detail, loggedByInitial: "A")
}

private let today = BabyDay(date: "2026-07-31", start: d("2026-07-30T17:30:00Z"))
private let unloggedNight = BabyDay(date: "2026-07-31", start: d("2026-07-30T20:00:00Z"), hasBedtime: false)
private let tonight = BabyDay(date: "2026-08-01", start: d("2026-07-31T17:30:00Z"), isTonight: true)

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
                    kind: .feed, status: TileStatus(value: "L12/R8", meta: "48 min ago"),
                    total: TileStatus(value: "20 min · 120 ml", meta: "2 feeds"), icon: .breastfeed),
                StatusRow(
                    kind: .diaper, status: TileStatus(value: "Poop, large", meta: "2h ago"),
                    total: TileStatus(value: "2", meta: "1 pee · 1 poop"), icon: .diaper),
                StatusRow(
                    kind: .vitaminD, status: TileStatus(value: "Ada", meta: "08:30"), total: nil, icon: .vitaminD),
            ])
    }

    @Test func swedish() {
        let feed = rows(busyDay, format: sv)[0]
        #expect(feed.status == TileStatus(value: "V12/H8", meta: "48 min sedan"))
        #expect(feed.total == TileStatus(value: "20 min · 120 ml", meta: "2 matningar"))
    }

    @Test func nothingLoggedShowsNotYetWithoutTotals() {
        #expect(
            rows(model()) == [
                StatusRow(kind: .feed, status: TileStatus(value: "Not yet"), icon: .bottle),
                StatusRow(kind: .diaper, status: TileStatus(value: "Not yet"), icon: .diaper),
                StatusRow(kind: .vitaminD, status: TileStatus(value: "Not given"), icon: .vitaminD),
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
                    kind: .feed, status: TileStatus(value: "Left", meta: "12 min"), icon: .breastfeed, running: true))
        let paused = model {
            $0.activeBreastfeed = ActiveBreastfeed(currentSide: .right, currentSideStartedAt: nil, isPaused: true)
        }
        #expect(rows(paused)[0].status == TileStatus(value: "Right", meta: "Paused"))
    }

    @Test func aBottleLastShowsTheBottleIcon() {
        let bottle = model { $0.lastFeed = LastFeed(detail: .bottle(amountMl: 90), at: d("2026-07-31T11:00:00Z")) }
        #expect(rows(bottle)[0].icon == .bottle)
        #expect(rows(bottle)[0].status == TileStatus(value: "Bottle", meta: "1h ago"))
    }

    @Test func lateVitaminDWarnsAndNotesYesterday() {
        let row = rows(model(), late: true, missed: true)[2]
        #expect(
            row
                == StatusRow(
                    kind: .vitaminD, status: TileStatus(value: "Not given", meta: "Missed yesterday"), icon: .vitaminD,
                    warning: true))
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
        _ target: SleepTrackTarget, asleep: Bool, start: String, now: String, from: String, to: String
    ) -> SleepTrack {
        SleepTrack(
            start: at(start), now: at(now), windowStart: at(from), windowEnd: at(to), target: target,
            asleep: asleep)
    }

    @Test func headerAsleepAwakeAndNotYet() {
        #expect(
            en.sleepCardHeader(runningSince: at("13:15"), awakeSince: nil, now: at("14:00"))
                == SleepCardHeader(symbol: "moon.fill", status: "Asleep", elapsed: "45 min", since: "since 13:15"))
        #expect(
            sv.sleepCardHeader(runningSince: nil, awakeSince: at("12:45"), now: at("14:00"))
                == SleepCardHeader(symbol: "sun.max.fill", status: "Vaken", elapsed: "1 h 15 min", since: "sedan 12:45")
        )
        #expect(
            en.sleepCardHeader(runningSince: nil, awakeSince: nil, now: at("14:00"))
                == SleepCardHeader(symbol: "moon.zzz", status: "Not yet", elapsed: nil, since: nil))
    }

    @Test func underTrackShowsTheWindowAndTimeLeft() {
        // Across midnight: fell asleep 21:02 the day before the morning window.
        let morning = SleepTrack(
            start: at("21:02", day: "2026-07-30"), now: at("21:47", day: "2026-07-30"), windowStart: at("07:10"),
            windowEnd: at("08:10"), target: .wake, asleep: true)
        #expect(en.sleepTrackLabel(morning) == "Wake 07:10–08:10 · In\u{00A0}9h\u{00A0}23m")
        #expect(sv.sleepTrackLabel(morning) == "Vaknar 07:10–08:10 · Om\u{00A0}9\u{00A0}h\u{00A0}23\u{00A0}min")
        let nap = track(.nap, asleep: false, start: "14:50", now: "16:05", from: "16:55", to: "17:25")
        #expect(en.sleepTrackLabel(nap) == "Next nap 16:55–17:25 · In\u{00A0}50\u{00A0}min")
        #expect(sv.sleepTrackLabel(nap) == "Nästa tupplur 16:55–17:25 · Om\u{00A0}50\u{00A0}min")
        let bed = track(.bedtime, asleep: false, start: "17:00", now: "18:00", from: "19:00", to: "19:30")
        #expect(en.sleepTrackLabel(bed) == "Bedtime 19:00–19:30 · In\u{00A0}1h")
        #expect(sv.sleepTrackLabel(bed) == "Läggdags 19:00–19:30 · Om\u{00A0}1\u{00A0}h")
        let napAsleep = track(.wake, asleep: true, start: "13:00", now: "13:40", from: "14:10", to: "14:40")
        #expect(en.sleepTrackLabel(napAsleep) == "Wake 14:10–14:40 · In\u{00A0}30\u{00A0}min")
    }

    @Test func underTrackInsideAndPastTheWindow() {
        let open = track(.nap, asleep: false, start: "14:50", now: "17:00", from: "16:55", to: "17:25")
        #expect(en.sleepTrackLabel(open) == "Next nap 16:55–17:25 · Window open")
        #expect(sv.sleepTrackLabel(open) == "Nästa tupplur 16:55–17:25 · Fönstret är öppet")
        let past = track(.wake, asleep: true, start: "13:00", now: "15:00", from: "14:10", to: "14:40")
        #expect(en.sleepTrackLabel(past) == "Wake 14:10–14:40 · Past typical window")
        #expect(sv.sleepTrackLabel(past) == "Vaknar 14:10–14:40 · Efter det vanliga fönstret")
        let point = track(.bedtime, asleep: false, start: "17:00", now: "18:00", from: "19:00", to: "19:00")
        #expect(en.sleepTrackLabel(point) == "Bedtime 19:00 · In\u{00A0}1h")
    }

    @Test func calloutsNameEachSection() {
        let night = SleepTrack(
            start: at("21:02", day: "2026-07-30"), now: at("21:47", day: "2026-07-30"), windowStart: at("07:10"),
            windowEnd: at("08:10"), target: .wake, asleep: true)
        #expect(en.sleepTrackCallout(night, .done) == SleepCallout(title: "Slept 45 min", range: "21:02–21:47"))
        #expect(sv.sleepTrackCallout(night, .done) == SleepCallout(title: "Sovit 45 min", range: "21:02–21:47"))
        #expect(
            en.sleepTrackCallout(night, .wait) == SleepCallout(title: "9h 23m to the window", range: "21:47–07:10"))
        #expect(
            sv.sleepTrackCallout(night, .wait) == SleepCallout(title: "9 h 23 min till fönstret", range: "21:47–07:10"))
        #expect(en.sleepTrackCallout(night, .window) == SleepCallout(title: "Wake window · 1h", range: "07:10–08:10"))
        #expect(
            sv.sleepTrackCallout(night, .window)
                == SleepCallout(title: "Uppvakningsfönster · 1 h", range: "07:10–08:10"))

        let nap = track(.nap, asleep: false, start: "14:50", now: "16:05", from: "16:55", to: "17:25")
        #expect(en.sleepTrackCallout(nap, .done) == SleepCallout(title: "Awake 1h 15m", range: "14:50–16:05"))
        #expect(sv.sleepTrackCallout(nap, .done) == SleepCallout(title: "Vaken 1 h 15 min", range: "14:50–16:05"))
        #expect(en.sleepTrackCallout(nap, .window) == SleepCallout(title: "Nap window · 30 min", range: "16:55–17:25"))
        #expect(
            sv.sleepTrackCallout(nap, .window) == SleepCallout(title: "Tupplursfönster · 30 min", range: "16:55–17:25"))

        let bed = track(.bedtime, asleep: false, start: "17:00", now: "18:00", from: "19:00", to: "19:30")
        #expect(
            en.sleepTrackCallout(bed, .window) == SleepCallout(title: "Bedtime window · 30 min", range: "19:00–19:30"))
        #expect(
            sv.sleepTrackCallout(bed, .window) == SleepCallout(title: "Läggdagsfönster · 30 min", range: "19:00–19:30"))
    }

    @Test func voiceOverReadsEveryActiveSection() {
        let open = track(.nap, asleep: false, start: "14:50", now: "17:00", from: "16:55", to: "17:25")
        #expect(
            en.sleepTrackSummary(open) == "Awake 2h 10m, 14:50–17:00. Nap window · 30 min, 16:55–17:25")
    }

    private func rows(_ stats: [SleepStat]) -> [String] { stats.map { "\($0.label) \($0.value)" } }

    @Test func statsShowLastNightNapsAndSinceBedtime() {
        // SWF-173 AC1: 19:30–06:30 and a nap 09:00–10:15.
        let totals = DailyTotals(
            sleepMinutes: 735, sleepCount: 2, nightMinutes: 660, napMinutes: 75, napCount: 1, longestStretchMinutes: 660
        )
        #expect(
            rows(en.sleepStats(totals, day: today, awake: true))
                == ["Last night 11h", "1 nap 1h 15m", "Since bedtime 12h 15m"])
        #expect(
            rows(sv.sleepStats(totals, day: today, awake: true))
                == ["I natt 11 h", "1 tupplur 1 h 15 min", "Sedan läggdags 12 h 15 min"])
        let nightOnly = DailyTotals(sleepMinutes: 400, sleepCount: 1, nightMinutes: 400)
        #expect(
            rows(sv.sleepStats(nightOnly, day: today, awake: true))
                == ["I natt 6 h 40 min", "0 tupplurar —", "Sedan läggdags 6 h 40 min"])
        // AC5: no night logged.
        let napsOnly = DailyTotals(sleepMinutes: 75, sleepCount: 1, napMinutes: 75, napCount: 1)
        #expect(
            rows(en.sleepStats(napsOnly, day: unloggedNight, awake: true))
                == ["Last night —", "1 nap 1h 15m", "Since 22:00 1h 15m"])
        #expect(
            rows(sv.sleepStats(napsOnly, day: unloggedNight, awake: true))
                == ["I natt —", "1 tupplur 1 h 15 min", "Sedan 22:00 1 h 15 min"])
    }

    @Test func statsShowTheNightWhileItGoesOn() {
        // AC2: 19:30–00:30, then asleep from 00:50 until now, 03:00.
        let totals = DailyTotals(sleepMinutes: 430, sleepCount: 2, nightMinutes: 430, longestStretchMinutes: 300)
        #expect(
            rows(en.sleepStats(totals, day: tonight, awake: false))
                == ["Tonight 7h 10m", "Waking 1", "Longest stretch 5h"])
        #expect(
            rows(sv.sleepStats(totals, day: tonight, awake: false))
                == ["I natt 7 h 10 min", "Uppvak 1", "Längsta passet 5 h"])
        // AC3: awake now is a waking too.
        #expect(en.sleepStats(totals, day: tonight, awake: true)[1].label == "Wakings")
        #expect(en.sleepStats(totals, day: tonight, awake: true)[1].value == "2")
        #expect(sv.sleepStats(totals, day: tonight, awake: true)[1].label == "Uppvak")
        #expect(
            en.sleepStats(totals, day: tonight, awake: false).map(\.kind.rawValue) == ["Night", "Wakings", "Stretch"])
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
