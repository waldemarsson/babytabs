import BabyTabsCore
import Foundation
import SwiftData
import Synchronization
import Testing

@testable import BabyTabs

/// SWF-173: a baby's day runs from bedtime to bedtime, and every screen counts it the same way.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct BabyDaySurfacesTests {
    private let en = TodayFormat(language: "en")
    private let sv = TodayFormat(language: "sv")

    private final class Clock: Sendable {
        private let time: Mutex<Date>
        init(_ time: Date) { self.time = Mutex(time) }
        var now: Date { time.withLock { $0 } }
        func set(_ now: Date) { time.withLock { $0 = now } }
    }

    /// Today's store on a clock the test moves.
    @MainActor
    private final class Env {
        let clock: Clock
        let local: LocalTestEnv
        let baby: Baby
        let today: TodayStore

        init(at time: Date, sleeps: [SleepInterval] = []) throws {
            let clock = Clock(time)
            self.clock = clock
            local = try LocalTestEnv(now: { clock.now })
            baby = try local.seedBaby(birthDate: "2026-06-01")
            today = TodayStore(session: local.session, defaults: local.defaults, clock: { clock.now })
            for sleep in sleeps { try add(sleep) }
        }

        func add(_ sleep: SleepInterval) throws {
            local.store.context.insert(
                StoredEvent(
                    babyId: baby.id, type: "sleep", startTime: sleep.start, endTime: sleep.end,
                    createdAt: sleep.start, updatedAt: sleep.start, loggedByName: "Alex",
                    dataJSON: sleep.kind.map { #"{"kind":"\#($0.rawValue)"}"# } ?? "{}"))
            try local.store.context.save()
        }

        func model() throws -> TodayViewModel {
            guard case .loaded(let model) = today.content else {
                throw TestFailure(message: "Today is \(today.content)")
            }
            return model
        }

        func card(_ format: TodayFormat) throws -> [String] {
            let stats = format.sleepCardStats(
                try model(), preferences: today.preferences, now: clock.now, nightWindow: today.nightWindow,
                predicted: today.sleepPrediction?.state)
            return (stats ?? []).map { "\($0.label) \($0.value)" }
        }

        func timeline(_ format: TodayFormat) throws -> [String] {
            format.timelineRows(
                try model(), now: clock.now, today: AppTimeZone.appDateString(at: clock.now),
                predicted: today.sleepPrediction?.state, nightWindow: today.nightWindow
            ).map(\.text)
        }

        func vitaminD(_ format: TodayFormat) throws -> String? {
            format.statusRows(
                try model(), preferences: today.preferences, isToday: today.followsToday, now: clock.now,
                nightWindow: today.nightWindow, missedVitaminDYesterday: today.missedVitaminDYesterday,
                vitaminDYesterday: today.vitaminDYesterday
            ).first { $0.kind == .vitaminD }?.detail
        }

        func label(_ format: TodayFormat) -> String {
            format.dayLabel(
                today.selectedDate, current: today.currentDay,
                today: AppTimeZone.appDateString(at: clock.now))
        }
    }

    private struct TestFailure: Error { let message: String }

    private func at(_ hhmm: String, _ day: String = "2026-11-20") -> Date { SleepFixture.at(day, hhmm) }

    private var wholeNight: SleepInterval { SleepFixture.sleep("2026-11-19", "19:30", "30:30") }
    private var nap: SleepInterval { SleepFixture.sleep("2026-11-20", "09:00", "10:15") }

    // MARK: AC6

    /// A night in three pieces that don't start or end on whole minutes, and a nap.
    @Test func everySurfaceShowsTheSameMinutes() async throws {
        let bed = SleepFixture.at("2026-11-19", "19:30")
        func piece(_ from: Double, _ to: Double) -> SleepInterval {
            SleepInterval(start: bed.addingTimeInterval(from), end: bed.addingTimeInterval(to))
        }
        // 5h 0m 24s + 3h 20m 24s + 2h 5m 24s = 10h 26m 12s: rounding each piece would lose a minute.
        let pieces = [piece(0, 18024), piece(19200, 31224), piece(32400, 39924)]
        let env = try Env(at: at("12:00"), sleeps: pieces + [nap])
        await env.today.start()

        // Today's card.
        #expect(try env.card(en) == ["Last night 10h 26m", "1 nap 1h 15m", "Since bedtime 11h 41m"])

        // The Sleep plan.
        let model = try env.model()
        let totals = TodayRules.buildDailyTotals(model.events, now: at("12:00"))
        let plan = try #require(en.sleepPlanDay(DaySleep(day: model.day, totals: totals)))
        #expect(plan.label == "Since bedtime" && plan.split == "10h\u{00A0}26m night · 1 nap 1h\u{00A0}15m")

        // The medium widget.
        #expect(try widgetLine(env, "en") == "Since bedtime 11h 41m")
        #expect(try widgetLine(env, "sv") == "Sedan läggdags 11 h 41 min")

        // Trends: the bar, its detail and the line under the chart.
        func trends() async throws -> SleepPatternStats {
            let clock = env.clock.now
            let charts = ChartsModel(
                session: env.local.session, babyId: env.baby.id, birthDate: env.baby.birthDate, clock: { clock })
            await charts.loadHistory(.sleep)
            guard case .ready(let stats) = charts.sleepStats(.totals) else {
                throw TestFailure(message: "\(charts.sleepStats(.totals))")
            }
            return stats
        }
        let detail = "Nov 20 · 11h 41m · 10h\u{00A0}26m night · 1 nap 1h\u{00A0}15m"
        let stats = try await trends()
        let bar = try #require(stats.days.last)
        #expect(bar.date == "2026-11-20" && bar.nightMinutes == 626 && bar.totalMinutes == 701)
        #expect(en.patternDayDetail(bar) == detail)
        #expect(en.sinceBedtime(stats) == "Since bedtime: \(plan.split)")

        // The same day opened the day after.
        env.clock.set(at("12:00", "2026-11-21"))
        await env.today.refresh()
        await env.today.showPreviousDay()
        #expect(env.label(en) == "Yesterday, Nov 20")
        let row = try #require(
            en.statusRows(
                try env.model(), preferences: env.today.preferences, isToday: false, now: at("12:00", "2026-11-21"),
                nightWindow: .default
            ).first { $0.kind == .sleep })
        #expect(row.total == TileStatus(value: "11h 41m", meta: plan.split))
        let later = try #require(try await trends().days.first { $0.date == "2026-11-20" })
        #expect(en.patternDayDetail(later) == detail)
    }

    private func widgetLine(_ env: Env, _ language: String) throws -> String {
        let now = env.clock.now
        let entries = SleepWidgetTimelineBuilder.buildTimeline(
            tracksSleep: true, babies: [try widgetInput(env)], configuredBabyId: nil, selectedBabyId: nil,
            showsNapPrediction: true, now: now, zone: AppTimeZone.current)
        guard case .ready(let snapshot) = try #require(entries.first).content else {
            throw TestFailure(message: "no snapshot")
        }
        return try widgetCopy(language).dayTotal(snapshot)
    }

    private func widgetInput(_ env: Env) throws -> SleepWidgetBabyInput {
        let now = env.clock.now
        return SleepWidgetBabyInput(
            id: env.baby.id, name: env.baby.name, birthDate: env.baby.birthDate,
            sleeps: try env.local.store.sleepIntervalsForPrediction(babyId: env.baby.id, asOf: now),
            activeSleepEventId: try env.local.store.today(babyId: env.baby.id).lastSleep.flatMap {
                $0.isActive ? $0.eventId.flatMap(UUID.init(uuidString:)) : nil
            })
    }

    private func widgetCopy(_ language: String) throws -> SleepWidgetCopy {
        let widgets = try #require(
            Bundle.main.builtInPlugInsURL.flatMap { Bundle(url: $0.appending(path: "BabyTabsWidgets.appex")) })
        return SleepWidgetCopy(language: language, bundle: widgets)
    }

    // MARK: AC1–3

    @Test func oneNightIsOneRow() async throws {
        let env = try Env(at: at("12:00"), sleeps: [wholeNight, nap])
        await env.today.start()
        #expect(env.label(en) == "Today, Nov 20")
        #expect(try env.card(sv) == ["I natt 11 h", "1 tupplur 1 h 15 min", "Sedan läggdags 12 h 15 min"])
        let events = try env.model().events
        #expect(events.map(\.at) == [nap.start, wholeNight.start])
        #expect(try env.timeline(en) == ["Nap, 1h 15m", "Night sleep, 11h"])
        #expect(try env.timeline(sv) == ["Tupplur, 1 h 15 min", "Nattsömn, 11 h"])
    }

    @Test func tonightStartsWithBedtime() async throws {
        let first = SleepFixture.sleep("2026-11-19", "19:30", "24:30")
        let env = try Env(at: at("01:30"), sleeps: [first, SleepInterval(start: at("00:50"), end: nil)])
        await env.today.start()
        #expect(try !env.model().events.isEmpty)
        env.clock.set(at("03:00"))
        await env.today.refresh()
        #expect(env.label(en) == "Tonight" && env.label(sv) == "I natt")
        #expect(try env.card(en) == ["Tonight 7h 10m", "Waking 1", "Longest stretch 5h"])
        #expect(try env.model().events.last?.at == first.start)
        #expect(try widgetLine(env, "en") == "Tonight 7h 10m")
        #expect(try widgetLine(env, "sv") == "I natt 7 h 10 min")
        // Awake now: a second waking, and the night's figures stay.
        await env.today.toggleSleep()
        #expect(try env.card(en) == ["Tonight 7h 10m", "Wakings 2", "Longest stretch 5h"])
    }

    // MARK: AC7

    /// The totals and the timeline cover the same day; a feed from before bedtime stays whole on it.
    @Test func feedsAndDiapersFollowTheDay() async throws {
        let env = try Env(at: at("12:00"), sleeps: [SleepFixture.sleep("2026-11-19", "19:30", "30:30")])
        let store = env.local.store
        // 19:10–19:40, across bedtime; 23:00–23:20, inside the night.
        for (from, to) in [("19:10", "19:40"), ("23:00", "23:20")] {
            let start = at(from, "2026-11-19")
            let end = at(to, "2026-11-19")
            store.context.insert(
                StoredEvent(
                    babyId: env.baby.id, type: "breast", startTime: start, endTime: end,
                    dataJSON: LocalEventJSON.encode(
                        BreastFeedPayload(segments: [BreastSegment(side: .left, startedAt: start, endedAt: end)]))))
        }
        try store.context.save()
        for time in ["19:00", "20:00", "23:30"] {
            _ = try store.logDiaper(
                babyId: env.baby.id, pee: true, poop: false, size: .small, changedAt: at(time, "2026-11-19"))
        }

        func feedAndDiapers() throws -> [String] {
            en.statusRows(
                try env.model(), preferences: env.today.preferences, isToday: env.today.followsToday,
                now: at("12:00"), nightWindow: .default
            )
            .filter { $0.kind != .vitaminD && $0.kind != .sleep }.map {
                "\($0.total?.value ?? "") / \($0.total?.meta ?? "")"
            }
        }
        await env.today.start()
        #expect(try feedAndDiapers() == ["1 feed / 20 min", "2 changes / 2 pee, 0 poop"])
        #expect(try env.model().events.count == 4)
        let minutes = try await breastMinutes(env)
        #expect(minutes["2026-11-20"] == 20 && minutes["2026-11-19"] == 30)
        await env.today.showPreviousDay()
        #expect(try feedAndDiapers() == ["1 feed / 30 min", "1 change / 1 pee, 0 poop"])
        #expect(try env.model().events.count == 2)
    }

    /// AC12: Trends' minutes per day.
    private func breastMinutes(_ env: Env) async throws -> [String: Int] {
        let now = env.clock.now
        let charts = ChartsModel(
            session: env.local.session, babyId: env.baby.id, birthDate: env.baby.birthDate, clock: { now })
        await charts.loadHistory(.breastfeeding)
        guard case .ready(let days) = charts.history(.breastfeeding) else {
            throw TestFailure(message: "\(charts.history(.breastfeeding))")
        }
        return Dictionary(uniqueKeysWithValues: days.map { ($0.date, $0.totalMinutes) })
    }

    // MARK: AC8

    @Test func vitaminDStaysOnTheCalendarDay() async throws {
        let env = try Env(at: at("08:00"), sleeps: [wholeNight, nap])
        _ = try env.local.store.logVitaminD(babyId: env.baby.id)
        env.clock.set(at("20:00"))
        try env.add(SleepInterval(start: at("19:30"), end: nil, kind: .night))
        await env.today.start()
        // Tonight belongs to the 21st, but the 20th's dose is still today's.
        #expect(env.today.currentDay.date == "2026-11-21" && env.today.currentDay.isTonight)
        #expect(try env.model().vitaminD?.at == at("08:00"))
        #expect(!env.today.missedVitaminDYesterday)
        #expect(try env.vitaminD(en) == "Given 08:00 by Alex")
        // Its row is on the day it was given.
        #expect(!(try env.model().events.contains { $0.detail.kind == .vitaminD }))
        await env.today.showPreviousDay()
        #expect(try env.model().events.contains { $0.detail.kind == .vitaminD })
        #expect(try env.model().vitaminD?.at == at("08:00"))
        await env.today.showNextDay()

        // After midnight a new dose is due, without anyone touching the screen; the night goes on.
        env.clock.set(at("00:01", "2026-11-21"))
        await env.today.refreshIfDayChanged()
        #expect(env.label(en) == "Tonight")
        #expect(try env.model().vitaminD == nil)
        #expect(!env.today.missedVitaminDYesterday)
        // While the night goes on, yesterday's dose is still the latest news (SWF-174 AC11).
        #expect(try env.vitaminD(en) == "Given yesterday 08:00")
        #expect(try env.vitaminD(sv) == "Given igår 08:00")
        env.clock.set(at("07:00", "2026-11-21"))
        await env.today.toggleSleep()
        #expect(env.label(en) == "Today, Nov 21")
        #expect(try env.vitaminD(en) == "Not given yet today")
        // The 21st had a bottle and no dose, so on the 22nd it was missed.
        env.clock.set(at("12:00", "2026-11-21"))
        _ = try env.local.store.logBottle(babyId: env.baby.id, amountMl: 90)
        env.clock.set(at("12:00", "2026-11-22"))
        await env.today.refresh()
        #expect(env.today.missedVitaminDYesterday)
    }

    // MARK: SWF-174

    /// AC18: the timeline's night and nap are the card's, also when a parent marked them by hand and while
    /// the running sleep is what the prediction says it is.
    @Test func rowsAreNightOrNapAsTheCardCounts() async throws {
        let markedNap = SleepInterval(start: at("22:30", "2026-11-19"), end: at("23:30", "2026-11-19"), kind: .nap)
        let markedNight = SleepInterval(start: at("19:00", "2026-11-19"), end: at("21:00", "2026-11-19"), kind: .night)
        let env = try Env(
            at: at("10:40"),
            sleeps: SleepFixture.regularDays(before: "2026-11-19", count: 14) + [
                markedNight, markedNap, SleepInterval(start: at("00:00"), end: at("07:00")),
                SleepInterval(start: at("10:00"), end: nil),
            ])
        await env.today.start()
        #expect(env.today.sleepPrediction?.state == .asleep)
        #expect(try env.timeline(en) == ["Nap, 40 min so far", "Night sleep, 7h", "Nap, 1h", "Night sleep, 2h"])
        #expect(try env.card(en) == ["Last night 9h", "2 naps 1h 40m", "Since bedtime 10h 40m"])

        // Started before the window opens, yet night by the prediction.
        let evening = try Env(
            at: at("21:00"), sleeps: SleepFixture.regularDays(before: "2026-11-20", count: 14) + [nap])
        try evening.add(SleepInterval(start: at("19:30"), end: nil))
        await evening.today.start()
        #expect(evening.today.sleepPrediction?.state == .nightSleep)
        #expect(try evening.timeline(en) == ["Night sleep, 1h 30m so far"])
        #expect(try evening.card(en).first == "Tonight 1h 30m")
    }

    /// AC21: an empty day after something was logged isn't a first day.
    @Test func knowsWhetherAnythingWasEverLogged() async throws {
        let env = try Env(at: at("12:00"))
        await env.today.start()
        #expect(try env.model().events.isEmpty && !env.today.hasLoggedEvents)
        _ = try env.local.store.logBottle(babyId: env.baby.id, amountMl: 90, fedAt: at("12:00", "2026-11-10"))
        await env.today.refresh()
        #expect(try env.model().events.isEmpty && env.today.hasLoggedEvents)
    }

    // MARK: AC9

    @Test func steppingBackFromTonight() async throws {
        let env = try Env(at: at("20:00"), sleeps: [wholeNight, nap])
        try env.add(SleepInterval(start: at("19:30"), end: nil, kind: .night))
        await env.today.start()
        #expect(env.label(en) == "Tonight" && env.today.selectedDate == "2026-11-21")
        await env.today.showPreviousDay()
        #expect(env.label(en) == "Today, Nov 20" && env.label(sv).hasPrefix("Idag, 20"))
        #expect(!env.today.followsToday)
        #expect(try env.model().events.map(\.at) == [nap.start, wholeNight.start])
        #expect(try env.model().day.end == at("19:30"))
        // At 03:00 it is yesterday.
        env.clock.set(at("03:00", "2026-11-21"))
        await env.today.refresh()
        #expect(env.label(en) == "Yesterday, Nov 20" && !env.today.followsToday)
        // Forward, and the calendar, come back to the current day.
        await env.today.showNextDay()
        #expect(env.label(en) == "Tonight" && env.today.followsToday)
        await env.today.showPreviousDay()
        await env.today.showDate("2026-11-21")
        #expect(env.label(en) == "Tonight" && env.today.followsToday)
        #expect(try env.model().runningSleepId != nil)
    }

    // MARK: AC10

    @Test(arguments: [true, false])
    func theDayChangesByItself(showsPrediction: Bool) async throws {
        // A sleep from 21:00 that nobody marked is a nap until the window opens at 22:00.
        let env = try Env(
            at: at("21:59"), sleeps: SleepFixture.regularDays(before: "2026-11-20", count: 14) + [nap])
        env.local.profile.setShowsNapPrediction(showsPrediction)
        try env.add(SleepInterval(start: at("21:00"), end: nil, kind: nil))
        await env.today.start()
        let before = env.today.currentDay
        #expect(showsPrediction || (!before.isTonight && before.date == "2026-11-20"))
        env.clock.set(at("22:01"))
        await env.today.recomputePredictionIfDue()
        await env.today.refreshIfDayChanged()
        #expect(env.label(en) == "Tonight" && env.today.selectedDate == "2026-11-21")
        #expect(try env.card(en).first == "Tonight 1h 01m")
        #expect(try env.model().events.map(\.at) == [at("21:00")])

        // Awake from 05:30; the window ends at 06:00.
        env.clock.set(at("05:30", "2026-11-21"))
        await env.today.toggleSleep()
        #expect(env.label(en) == "Tonight")
        env.clock.set(at("05:59", "2026-11-21"))
        await env.today.refreshIfDayChanged()
        #expect(env.label(en) == "Tonight")
        env.clock.set(at("06:01", "2026-11-21"))
        await env.today.recomputePredictionIfDue()
        await env.today.refreshIfDayChanged()
        #expect(env.label(en) == "Today, Nov 21")
        #expect(try env.card(en) == ["Last night 8h 30m", "0 naps —", "Since bedtime 8h 30m"])
    }

    @Test func aPastDayStaysPut() async throws {
        let env = try Env(at: at("21:59"), sleeps: [wholeNight, nap, SleepInterval(start: at("21:00"), end: nil)])
        await env.today.start()
        await env.today.showDate("2026-11-19")
        env.clock.set(at("06:01", "2026-11-21"))
        await env.today.refreshIfDayChanged()
        #expect(env.today.selectedDate == "2026-11-19" && !env.today.followsToday)
    }

    // MARK: AC14

    @Test func theWidgetsLineForAnUnloggedNight() async throws {
        let env = try Env(at: at("12:00"), sleeps: [nap])
        #expect(try widgetLine(env, "en") == "Since 22:00 1h 15m")
        #expect(try widgetLine(env, "sv") == "Sedan 22:00 1 h 15 min")
    }

    /// Two naps and a third running: the Live Activity's number is the card's count.
    @Test func theLiveActivityCountsNapsLikeTheCard() async throws {
        let naps = [("01:00", "01:20"), ("09:00", "10:15"), ("12:45", "13:30")]
        let env = try Env(
            at: at("16:20"),
            sleeps: naps.map {
                let sleep = SleepFixture.sleep("2026-11-20", $0.0, $0.1)
                return SleepInterval(start: sleep.start, end: sleep.end, kind: .nap)
            } + [SleepInterval(start: at("16:00"), end: nil)])
        await env.today.start()
        #expect(try env.card(en)[1].hasPrefix("4 naps"))
        let running = try #require(try env.model().runningSleepId.flatMap(UUID.init(uuidString:)))
        let desired = SleepLiveActivityPlanner.desired(
            babies: [
                SleepLiveActivityPlanner.Baby(
                    id: env.baby.id, name: env.baby.name, running: (running, at("16:00")),
                    sleeps: try env.local.store.sleepIntervalsForPrediction(babyId: env.baby.id, asOf: at("16:20")),
                    prediction: env.today.sleepPrediction, nightWindow: .default)
            ], tracksSleep: true, showsPrediction: true, now: at("16:20"))
        #expect(desired.first?.kind == .nap(ordinal: 4))
    }

    // MARK: Sleep tracking off

    @Test func withoutSleepTrackingTheDayChangesWhenTheWindowOpens() async throws {
        let env = try Env(at: at("21:59"))
        var preferences = try #require(try env.local.store.household()?.preferences)
        preferences.trackSleep = false
        _ = try env.local.store.updatePreferences(preferences)
        _ = try env.local.store.logBottle(babyId: env.baby.id, amountMl: 90, fedAt: at("18:00"))
        await env.today.start()
        #expect(env.today.currentDay.date == "2026-11-20" && env.today.dayEvents.count == 1)
        env.clock.set(at("22:00"))
        await env.today.refreshIfDayChanged()
        #expect(env.today.currentDay.date == "2026-11-21" && !env.today.currentDay.isTonight)
        #expect(env.today.dayEvents.isEmpty)
    }
}
