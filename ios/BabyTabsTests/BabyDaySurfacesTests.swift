import BabyTabsCore
import Foundation
import SwiftData
import Synchronization
import Testing

@testable import BabyTabs

/// SWF-187: a day is the calendar day, a sleep across midnight is split, and every screen counts it the same way.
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
                predicted: today.predictedState)
            return (stats ?? []).map { "\($0.label) \($0.value)" }
        }

        func timeline(_ format: TodayFormat) throws -> [String] {
            format.timelineRows(
                try model(), now: clock.now, today: AppTimeZone.appDateString(at: clock.now),
                predicted: today.predictedState, nightWindow: today.nightWindow
            ).map(\.text)
        }

        func vitaminD(_ format: TodayFormat) throws -> String? {
            format.statusRows(
                try model(), preferences: today.preferences, isToday: today.followsToday, now: clock.now,
                nightWindow: today.nightWindow, missedVitaminDYesterday: today.missedVitaminDYesterday
            ).first { $0.kind == .vitaminD }?.detail
        }

        func rows(_ format: TodayFormat) throws -> [StatusRow] {
            format.statusRows(
                try model(), preferences: today.preferences, isToday: today.followsToday, now: clock.now,
                nightWindow: today.nightWindow, predicted: today.predictedState)
        }

        func sublines(_ format: TodayFormat) throws -> [String?] {
            format.timelineRows(
                try model(), now: clock.now, today: AppTimeZone.appDateString(at: clock.now),
                predicted: today.predictedState, nightWindow: today.nightWindow
            ).map(\.subline)
        }

        func label(_ format: TodayFormat) -> String {
            format.dayLabel(today.selectedDate, today: AppTimeZone.appDateString(at: clock.now))
        }
    }

    private struct TestFailure: Error { let message: String }

    private func at(_ hhmm: String, _ day: String = "2026-11-20") -> Date { SleepFixture.at(day, hhmm) }

    private var wholeNight: SleepInterval { SleepFixture.sleep("2026-11-19", "19:30", "30:30") }
    private var nap: SleepInterval { SleepFixture.sleep("2026-11-20", "09:00", "10:15") }

    // MARK: AC21

    /// A night in three pieces that don't start or end on whole minutes, split at midnight, and a nap; the
    /// next night is on its way in the evening and after midnight. Each case: the clock, today's figures and
    /// yesterday's.
    @Test(arguments: [
        ("2026-11-20", "12:00", (356, 75), (270, 0)), ("2026-11-20", "23:00", (566, 75), (270, 0)),
        ("2026-11-21", "01:30", (70, 0), (626, 75)),
    ])
    func everySurfaceShowsTheSameMinutes(date: String, time: String, today: (Int, Int), yesterday: (Int, Int))
        async throws
    {
        func night(_ evening: String) -> [SleepInterval] {
            let bed = at("19:30", evening)
            // 19:30–00:30:24, 00:50–04:10:24 and 04:30–06:35:24: rounding each piece would lose a minute.
            return [(0, 18024), (19200, 31224), (32400, 39924)].map {
                SleepInterval(start: bed.addingTimeInterval($0.0), end: bed.addingTimeInterval($0.1))
            }
        }
        let now = at(time, date)
        let started = night("2026-11-20").filter { $0.start < now }.map {
            SleepInterval(start: $0.start, end: $0.end! > now ? nil : $0.end)
        }
        let env = try Env(at: now, sleeps: night("2026-11-19") + [nap] + started)
        await env.today.start()
        #expect(env.today.selectedDate == date)

        let total = en.sleepTotal(minutes: today.0 + today.1)
        // Today's card.
        let card = try env.card(en)
        #expect(card.first == "Night \(en.sleepTotal(minutes: today.0))" && card.last == "Today \(total)")
        // The Sleep plan.
        let model = try env.model()
        let totals = TodayRules.buildDailyTotals(
            model.events, day: model.day, now: now, predicted: env.today.predictedState)
        #expect(en.sleepPlanStats(DaySleep(totals: totals)).map { "\($0.label) \($0.value)" } == card)
        // The medium widget.
        #expect(try widgetLine(env, "en") == "Today \(total)")
        // Trends.
        let charts = ChartsModel(
            session: env.local.session, babyId: env.baby.id, birthDate: env.baby.birthDate, clock: { now })
        await charts.load(.sleep)
        let stats = try #require(charts.sleep.stats)
        let bars = stats.days.suffix(2)
        #expect(
            bars.map(\.nightMinutes) == [yesterday.0, today.0] && bars.map(\.napMinutes) == [yesterday.1, today.1])
        #expect(bars.last?.date == date)
        // The pattern draws what the figures say, to the minute.
        for bar in bars {
            let drawn = bar.blocks.reduce(0) { $0 + ($1.endHour - $1.startHour) * 60 }
            #expect(abs(drawn - Double(bar.totalMinutes)) <= 1)
        }

        // Yesterday's row, opened now.
        await env.today.showPreviousDay()
        let row = try #require(try env.rows(en).first { $0.kind == .sleep })
        #expect(row.total?.value == en.sleepTotal(minutes: yesterday.0 + yesterday.1))
        let bar = try #require(bars.first)
        #expect(en.patternDayDetail(bar).contains(" · \(try #require(row.total?.value)) · "))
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

    // MARK: AC1–4, 6

    @Test func atNoon() async throws {
        let env = try Env(at: at("12:00"), sleeps: [wholeNight, nap])
        await env.today.start()
        #expect(env.label(en) == "Today, Nov 20" && env.label(sv) == "Idag, 20 nov.")
        #expect(try env.card(en) == ["Night 6h 30m", "1 nap 1h 15m", "Today 7h 45m"])
        #expect(try env.card(sv) == ["Natt 6 h 30 min", "1 tupplur 1 h 15 min", "Idag 7 h 45 min"])
        #expect(try env.model().events.map(\.at) == [nap.start, wholeNight.start])
        #expect(try env.timeline(en) == ["Nap, 1h 15m", "Night sleep, 6h 30m"])
        #expect(try env.timeline(sv) == ["Tupplur, 1 h 15 min", "Nattsömn, 6 h 30 min"])
        #expect(try env.sublines(en) == ["until 10:15", "prev. day · until 06:30"])
        await env.today.showPreviousDay()
        #expect(env.label(en) == "Yesterday, Nov 19")
        #expect(try env.timeline(en) == ["Night sleep, 4h 30m"])
        #expect(try env.sublines(en) == ["until 06:30 · into today"])
        #expect(try env.rows(en).first?.total?.value == "4h 30m")
    }

    /// 23:00 and 01:30, asleep since 19:30, with the app open from one to the other.
    @Test func inTheEveningAndAfterMidnight() async throws {
        let env = try Env(at: at("23:00"), sleeps: [wholeNight, nap, SleepInterval(start: at("19:30"), end: nil)])
        await env.today.start()
        #expect(env.label(en) == "Today, Nov 20")
        #expect(try env.card(en) == ["Night 10h", "1 nap 1h 15m", "Today 11h 15m"])
        #expect(try env.timeline(en) == ["Night sleep, 3h 30m so far", "Nap, 1h 15m", "Night sleep, 6h 30m"])

        env.clock.set(at("01:30", "2026-11-21"))
        await env.today.refreshIfDayChanged()
        #expect(env.label(en) == "Today, Nov 21")
        #expect(try env.card(en) == ["Night 1h 30m", "0 naps —", "Today 1h 30m"])
        #expect(try env.card(sv) == ["Natt 1 h 30 min", "0 tupplurar —", "Idag 1 h 30 min"])
        #expect(try env.timeline(en) == ["Night sleep, 1h 30m so far"])
        #expect(try env.timeline(sv) == ["Nattsömn, 1 h 30 min hittills"])
        #expect(try env.sublines(en) == ["prev. day"])
        // The column above still has the whole stretch.
        let asleep = en.sleepColumns(
            runningSince: try env.model().runningSleepStartedAt, awakeSince: nil, track: nil, now: env.clock.now)
        #expect(asleep == [SleepColumn(label: "Asleep", value: "6h", detail: "since 19:30")])

        await env.today.showPreviousDay()
        #expect(env.label(en) == "Yesterday, Nov 20")
        #expect(try env.timeline(en) == ["Night sleep, 4h 30m", "Nap, 1h 15m", "Night sleep, 6h 30m"])
        #expect(try env.sublines(en) == ["into today", "until 10:15", "prev. day · until 06:30"])
        #expect(try env.sublines(sv).first == "till idag")
        #expect(try env.rows(en).first?.total?.value == "12h 15m")
    }

    /// Started before the night window: night by the prediction, on yesterday's page too.
    @Test func aRunningSleepIsTheSameKindOnBothDays() async throws {
        let env = try Env(
            at: at("20:00"),
            sleeps: SleepFixture.regularDays(before: "2026-11-20", count: 14) + [
                nap, SleepInterval(start: at("19:30"), end: nil),
            ])
        await env.today.start()
        #expect(env.today.predictedState == .nightSleep)
        #expect(try env.timeline(en).first == "Night sleep, 30 min so far")
        await env.today.showPreviousDay()
        #expect(env.today.sleepPrediction == nil && env.today.predictedState == .nightSleep)
    }

    /// AC6: a sleep that ends at 00:00 is on its own day only, and one of more than a day is on all of its days.
    @Test func aSleepIsOnTheDaysItHasTimeIn() async throws {
        let env = try Env(
            at: at("12:00", "2026-11-23"),
            sleeps: [SleepFixture.sleep("2026-11-19", "20:00", "24:00"), SleepInterval(start: at("22:00"), end: nil)])
        await env.today.start()
        func lengths(_ date: String) throws -> [String] {
            en.timelineRows(
                TodayRules.buildTodayViewModel(
                    today: try env.local.store.today(babyId: env.baby.id, date: date),
                    events: try env.local.store.events(babyId: env.baby.id, date: date), fetchedAt: env.clock.now,
                    day: try BabyDay(date)),
                now: env.clock.now, today: "2026-11-23", predicted: nil, nightWindow: .default
            ).map { [$0.text, $0.subline].compactMap { $0 }.joined(separator: " · ") }
        }
        #expect(try lengths("2026-11-19") == ["Night sleep, 4h · until 00:00"])
        #expect(try lengths("2026-11-20") == ["Night sleep, 2h · into next day"])
        #expect(try lengths("2026-11-21") == ["Night sleep, 24h · prev. day · into next day"])
        #expect(try lengths("2026-11-22") == ["Night sleep, 24h · prev. day · into today"])
        #expect(try lengths("2026-11-23") == ["Night sleep, 12h so far · prev. day"])
    }

    // MARK: AC7

    @Test(arguments: [true, false])
    func editingFromEitherDayActsOnTheWholeSleep(fromYesterday: Bool) async throws {
        let env = try Env(at: at("12:00"), sleeps: [wholeNight, nap])
        await env.today.start()
        if fromYesterday { await env.today.showPreviousDay() }
        let id = try #require(try env.model().events.last?.id)
        let draft = try #require(env.today.event(id: id).flatMap(EventDraft.init))
        #expect(draft.fields == .sleep(start: wholeNight.start, end: wholeNight.end!))
        #expect(draft.original.detail == .sleep(durationMinutes: 660, isActive: false))
        let model = EventEditModel(store: env.today, draft: draft)
        model.draft.fields = .sleep(start: at("20:00", "2026-11-19"), end: at("07:00"))
        await model.save()
        #expect(model.finished && env.today.followsToday != fromYesterday)
        if fromYesterday {
            #expect(try env.timeline(en) == ["Night sleep, 4h"])
            await env.today.showNextDay()
        }
        #expect(try env.card(en) == ["Night 7h", "1 nap 1h 15m", "Today 8h 15m"])
    }

    @Test(arguments: [true, false])
    func deletingFromEitherDayDeletesTheWholeSleep(fromYesterday: Bool) async throws {
        let env = try Env(at: at("12:00"), sleeps: [wholeNight, nap])
        await env.today.start()
        if fromYesterday { await env.today.showPreviousDay() }
        await env.today.deleteEvent(id: try #require(try env.model().events.last?.id))
        #expect(try env.local.store.events(babyId: env.baby.id, date: "2026-11-19").isEmpty)
        #expect(try env.local.store.events(babyId: env.baby.id, date: "2026-11-20").count == 1)
    }

    /// Stopped after midnight, "Saved" says the whole length.
    @Test func savedShowsTheWholeLength() {
        #expect(
            en.savedSleep(minutes: 660, startedAt: wholeNight.start, endedAt: wholeNight.end!) == "11h · 19:30–06:30")
        #expect(
            sv.savedSleep(minutes: 660, startedAt: wholeNight.start, endedAt: wholeNight.end!) == "11 h · 19:30–06:30")
    }

    // MARK: AC8

    /// A breastfeed across midnight and the diapers are whole on the day they start; at night the rows read
    /// as by day.
    @Test func feedsAndDiapersCountOnTheDayTheyStart() async throws {
        let env = try Env(at: at("01:30"), sleeps: [SleepFixture.sleep("2026-11-19", "19:30", "23:45")])
        let store = env.local.store
        for (from, to) in [("23:50", "24:10"), ("24:40", "24:58")] {
            let start = at(from, "2026-11-19")
            let end = at(to, "2026-11-19")
            store.context.insert(
                StoredEvent(
                    babyId: env.baby.id, type: "breast", startTime: start, endTime: end,
                    dataJSON: LocalEventJSON.encode(
                        BreastFeedPayload(segments: [BreastSegment(side: .left, startedAt: start, endedAt: end)]))))
        }
        try store.context.save()
        for time in ["19:00", "23:50", "24:20"] {
            _ = try store.logDiaper(
                babyId: env.baby.id, pee: true, poop: false, size: .small, changedAt: at(time, "2026-11-19"))
        }
        func feedAndDiapers(_ format: TodayFormat) throws -> [String] {
            try env.rows(format).filter { $0.kind != .vitaminD && $0.kind != .sleep }.map {
                "\($0.total?.value ?? "") / \($0.total?.meta ?? "")"
            }
        }
        await env.today.start()
        #expect(try feedAndDiapers(en) == ["1 feed / 18 min", "1 change / 1 pee, 0 poop"])
        #expect(try feedAndDiapers(sv) == ["1 matning / 18 min", "1 byte / 1 kiss, 0 bajs"])
        // Last night's sleep ended before midnight, so it isn't here.
        #expect(try env.model().events.count == 2)
        let minutes = try await breastMinutes(env)
        #expect(minutes["2026-11-20"] == 18 && minutes["2026-11-19"] == 20)
        await env.today.showPreviousDay()
        #expect(try feedAndDiapers(en) == ["1 feed / 20 min", "2 changes / 2 pee, 0 poop"])
        #expect(try env.model().events.count == 4)
    }

    /// AC18: Trends' minutes per day.
    private func breastMinutes(_ env: Env) async throws -> [String: Int] {
        let now = env.clock.now
        let charts = ChartsModel(
            session: env.local.session, babyId: env.baby.id, birthDate: env.baby.birthDate, clock: { now })
        await charts.load(.breastfeeding)
        let days = try #require(charts.breastfeeding.stats).days
        return Dictionary(uniqueKeysWithValues: days.map { ($0.date, $0.totalMinutes) })
    }

    // MARK: AC11

    @Test func vitaminDIsOneDosePerDay() async throws {
        let env = try Env(at: at("08:00"), sleeps: [wholeNight, nap])
        _ = try env.local.store.logVitaminD(babyId: env.baby.id)
        try env.add(SleepInterval(start: at("19:30"), end: nil, kind: .night))
        env.clock.set(at("23:59"))
        await env.today.start()
        #expect(try env.vitaminD(en) == "Given 08:00 by Alex")
        #expect(try env.model().events.contains { $0.detail.kind == .vitaminD })
        // After midnight a new dose is due, without anyone touching the screen, though the night goes on.
        env.clock.set(at("00:00", "2026-11-21"))
        await env.today.refreshIfDayChanged()
        #expect(try env.model().vitaminD == nil && !env.today.missedVitaminDYesterday)
        #expect(try env.vitaminD(en) == "Not given yet today")
        #expect(try env.vitaminD(sv) == "Inte given idag än")
        // The 21st had a bottle and no dose, so on the 22nd it was missed.
        env.clock.set(at("12:00", "2026-11-21"))
        _ = try env.local.store.logBottle(babyId: env.baby.id, amountMl: 90)
        env.clock.set(at("12:00", "2026-11-22"))
        await env.today.refresh()
        #expect(env.today.missedVitaminDYesterday)
    }

    /// Only a sleep carried into yesterday is no sign that yesterday was logged.
    @Test func aNightCarriedIntoYesterdayIsNoMissedDose() async throws {
        let env = try Env(at: at("12:00", "2026-11-21"), sleeps: [wholeNight])
        await env.today.start()
        #expect(!env.today.missedVitaminDYesterday)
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
        #expect(try env.timeline(en) == ["Nap, 40 min so far", "Night sleep, 7h"])
        #expect(try env.card(en) == ["Night 7h", "1 nap 40 min", "Today 7h 40m"])
        await env.today.showPreviousDay()
        // With the end of the regular night before.
        #expect(try env.timeline(en) == ["Nap, 1h", "Night sleep, 2h", "Night sleep, 6h 30m"])
        #expect(try env.rows(en).first?.total?.value == "9h 30m")

        // Started before the window opens, yet night by the prediction.
        let evening = try Env(
            at: at("21:00"), sleeps: SleepFixture.regularDays(before: "2026-11-20", count: 14) + [nap])
        try evening.add(SleepInterval(start: at("19:30"), end: nil))
        await evening.today.start()
        #expect(evening.today.sleepPrediction?.state == .nightSleep)
        #expect(try evening.timeline(en) == ["Night sleep, 1h 30m so far", "Nap, 1h 15m", "Night sleep, 6h 30m"])
        #expect(try evening.card(en).first == "Night 8h")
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

    @Test func theArrowsAndTheCalendarStepCalendarDates() async throws {
        let env = try Env(at: at("23:00"), sleeps: [wholeNight, nap, SleepInterval(start: at("19:30"), end: nil)])
        await env.today.start()
        #expect(env.label(en) == "Today, Nov 20" && env.today.selectedDate == "2026-11-20")
        await env.today.showNextDay()
        #expect(env.today.selectedDate == "2026-11-20" && env.today.followsToday)
        await env.today.showPreviousDay()
        #expect(env.label(en) == "Yesterday, Nov 19" && env.label(sv) == "Igår, 19 nov." && !env.today.followsToday)
        await env.today.showPreviousDay()
        #expect(env.label(en) == "Wed, Nov 18" && env.label(sv) == "ons 18 nov.")
        await env.today.showNextDay()
        await env.today.showNextDay()
        #expect(env.label(en) == "Today, Nov 20" && env.today.followsToday)
        #expect(try env.model().runningSleepId != nil)
        await env.today.showPreviousDay()
        await env.today.showDate("2026-11-21")
        #expect(env.today.selectedDate == "2026-11-20" && env.today.followsToday)
    }

    // MARK: AC10

    /// Asleep or up, with or without predictions, with Sleep tracking on or off: only 00:00 changes the day.
    @Test(arguments: [(true, true), (true, false), (false, true), (false, false)])
    func theDayChangesAtMidnightByItself(tracksSleep: Bool, asleep: Bool) async throws {
        let env = try Env(
            at: at("19:29"), sleeps: SleepFixture.regularDays(before: "2026-11-20", count: 14) + [nap])
        env.local.profile.setShowsNapPrediction(tracksSleep)
        var preferences = try #require(try env.local.store.household()?.preferences)
        preferences.trackSleep = tracksSleep
        _ = try env.local.store.updatePreferences(preferences)
        _ = try env.local.store.logBottle(babyId: env.baby.id, amountMl: 90, fedAt: at("18:00"))
        if asleep { try env.add(SleepInterval(start: at("19:30"), end: nil)) }
        await env.today.start()
        for time in ["19:31", "22:01", "23:59"] {
            env.clock.set(at(time))
            await env.today.recomputePredictionIfDue()
            await env.today.refreshIfDayChanged()
            #expect(env.label(en) == "Today, Nov 20", "\(time)")
            #expect(try env.model().events.contains { $0.detail == .bottle(amountMl: 90) })
        }
        env.clock.set(at("00:00", "2026-11-21"))
        await env.today.refreshIfDayChanged()
        #expect(env.label(en) == "Today, Nov 21" && env.today.selectedDate == "2026-11-21")
        #expect(try env.model().events.count == (asleep ? 1 : 0))
        for time in ["05:59", "06:01"] {
            env.clock.set(at(time, "2026-11-21"))
            await env.today.recomputePredictionIfDue()
            await env.today.refreshIfDayChanged()
            #expect(env.label(en) == "Today, Nov 21", "\(time)")
        }
    }

    @Test func aPastDayStaysPut() async throws {
        let env = try Env(at: at("23:59"), sleeps: [wholeNight, nap, SleepInterval(start: at("21:00"), end: nil)])
        await env.today.start()
        await env.today.showDate("2026-11-19")
        env.clock.set(at("00:01", "2026-11-21"))
        await env.today.refreshIfDayChanged()
        #expect(env.today.selectedDate == "2026-11-19" && !env.today.followsToday)
        await env.today.refresh()
        #expect(env.today.selectedDate == "2026-11-19" && env.label(en) == "Thu, Nov 19")
    }

    // MARK: AC4, 19, 20

    @Test func noNightLogged() async throws {
        let env = try Env(at: at("12:00"), sleeps: [nap])
        await env.today.start()
        #expect(try env.card(en) == ["Night —", "1 nap 1h 15m", "Today 1h 15m"])
        #expect(try env.card(sv) == ["Natt —", "1 tupplur 1 h 15 min", "Idag 1 h 15 min"])
    }

    @Test func theWidgetsLineStartsOverAtMidnight() async throws {
        let env = try Env(at: at("12:00"), sleeps: [wholeNight, nap])
        #expect(try widgetLine(env, "en") == "Today 7h 45m")
        #expect(try widgetLine(env, "sv") == "Idag 7 h 45 min")
        env.clock.set(at("22:30"))
        let entries = SleepWidgetTimelineBuilder.buildTimeline(
            tracksSleep: true, babies: [try widgetInput(env)], configuredBabyId: nil, selectedBabyId: nil,
            showsNapPrediction: true, now: env.clock.now, zone: AppTimeZone.current)
        let atMidnight = try #require(entries.first { $0.date == at("00:00", "2026-11-21") })
        guard case .ready(let snapshot) = atMidnight.content else { throw TestFailure(message: "no snapshot") }
        #expect(snapshot.daySleepMinutes == 0)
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
}
