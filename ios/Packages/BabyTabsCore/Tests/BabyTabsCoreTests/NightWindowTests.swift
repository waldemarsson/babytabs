import Foundation
import Testing

@testable import BabyTabsCore

/// SWF-114: a baby's night window drives every night/nap call.
private typealias F = SleepFixture
private let early = NightWindow(startMinute: 19 * 60, endMinute: 8 * 60)!
private let zone = AppTimeZone.defaultZone

@Suite struct NightWindowTests {
    @Test func defaultIs2200To0600() {
        #expect(NightWindow.default.startMinute == 22 * 60 && NightWindow.default.endMinute == 6 * 60)
    }

    /// Minutes: 17:00–03:00 (10 h) and 23:45–11:00 are the outer edges; 18 h and 3 h 15 min fail the length.
    @Test(
        arguments: [
            (1020, 180, true), (1425, 660, true), (1140, 480, true), (1020, 660, false), (1425, 180, false),
            (1005, 360, false), (1320, 675, false), (1320, 165, false),
        ] as [(Int, Int, Bool)])
    func validatesEdgesAndLength(start: Int, end: Int, valid: Bool) {
        #expect((NightWindow(startMinute: start, endMinute: end) != nil) == valid)
    }

    @Test(
        arguments: [
            (nil, nil), (1140, nil), (nil, 480), (720, 480), (1140, 1380), (-5, 99_999),
        ] as [(Int?, Int?)])
    func missingPartialOrInvalidResolvesToDefault(start: Int?, end: Int?) {
        #expect(NightWindow.resolve(startMinute: start, endMinute: end) == .default)
    }

    /// The pickers only offer pairs that pass validation, on the 15-minute grid.
    @Test func pickerOptionsKeepTheWindowValid() throws {
        #expect(NightWindow.default.startOptions().first == 17 * 60)
        #expect(NightWindow.default.startOptions().last == 23 * 60 + 45)
        #expect(NightWindow.default.endOptions() == Array(stride(from: 3 * 60, through: 11 * 60, by: 15)))
        let late = try #require(NightWindow(startMinute: 23 * 60 + 45, endMinute: 9 * 60))
        #expect(late.endOptions().first == 3 * 60 + 45)  // 4 h
        let earliest = try #require(NightWindow(startMinute: 17 * 60, endMinute: 6 * 60))
        #expect(earliest.endOptions().last == 9 * 60)  // 16 h
        #expect(early.startOptions().allSatisfy { $0 % 15 == 0 })
    }

    @Test func aValidPairResolvesToItself() {
        #expect(NightWindow.resolve(startMinute: 19 * 60, endMinute: 8 * 60) == early)
    }

    /// Windows as (start, end) minutes and the expected bedtime range.
    @Test(
        arguments: [
            (1320, 360, 1080, 1290), (1140, 480, 1080, 1290), (1020, 360, 1020, 1290), (1425, 540, 1080, 1395),
            (1370, 540, 1080, 1335),
        ] as [(Int, Int, Int, Int)])
    func bedtimeRangeFollowsTheWindow(start: Int, end: Int, low: Int, high: Int) throws {
        let window = try #require(NightWindow(startMinute: start, endMinute: end))
        #expect(SleepPlanOverrides.bedtimeRange(for: window) == low...high)
    }
}

extension NightSleepRuleTests {
    private func custom(_ day: String, _ from: String, _ endDay: String, _ to: String, kind: SleepKind? = nil) -> Bool {
        NightSleepRule.isNight(start: F.at(day, from), end: F.at(endDay, to), kind: kind, window: early)
    }

    private func onset(_ day: String, _ from: String, _ endDay: String, _ to: String) -> Date? {
        NightSleepRule.nightOnset(
            start: SleepPredictionEngine.hours(F.at(day, from)), end: SleepPredictionEngine.hours(F.at(endDay, to)),
            window: early, zone: zone
        ).map(SleepPredictionEngine.date)
    }

    /// AC1: under 19:00–08:00 a 06:10–08:00 return to sleep is night and joins the 19:30–05:45 piece's night.
    @Test func aBackToSleepPieceJoinsTheCustomNight() {
        #expect(custom("2026-11-21", "06:10", "2026-11-21", "08:00"))
        #expect(!NightSleepRule.isNight(start: F.at("2026-11-21", "06:10"), end: F.at("2026-11-21", "08:00")))
        let evening = onset("2026-11-20", "19:30", "2026-11-21", "05:45")
        #expect(evening == F.at("2026-11-20", "19:00"))
        #expect(onset("2026-11-21", "06:10", "2026-11-21", "08:00") == evening)
    }

    /// Half-open edges under a custom window.
    @Test func touchingACustomEdgeIsANap() {
        #expect(!custom("2026-11-20", "18:00", "2026-11-20", "19:00"))
        #expect(!custom("2026-11-21", "08:00", "2026-11-21", "09:00"))
        #expect(custom("2026-11-20", "18:00", "2026-11-20", "19:01"))
        #expect(custom("2026-11-21", "07:59", "2026-11-21", "09:00"))
    }

    /// AC2: the parent's call beats any window.
    @Test func theParentsCallWinsOverACustomWindow() {
        #expect(!custom("2026-11-21", "06:10", "2026-11-21", "08:00", kind: .nap))
        #expect(custom("2026-11-21", "13:00", "2026-11-21", "14:00", kind: .night))
        #expect(
            NightSleepRule.effectiveKind(
                start: F.at("2026-11-21", "06:10"), end: F.at("2026-11-21", "08:00"), kind: nil, window: early)
                == .night)
    }

    /// DST: the evening and morning pieces of one night share one onset, 19:00 on the local wall clock.
    @Test(arguments: [("2026-10-24", "2026-10-25"), ("2026-03-28", "2026-03-29")])
    func aCustomNightAcrossDSTHasOneOnset(evening: String, morning: String) {
        let first = onset(evening, "19:30", morning, "05:45")
        #expect(first == F.at(evening, "19:00"))
        #expect(onset(morning, "06:10", morning, "08:00") == first)
        #expect(onset(morning, "02:00", morning, "03:00") == first)
    }
}

extension BuildDailyTotalsTests {
    private func sleep(_ start: Date, _ end: Date?, dayMinutes: Int? = nil) -> TimelineEvent {
        let minutes = Int(((end ?? start).timeIntervalSince(start) / 60).rounded())
        return TimelineEvent(
            id: UUID().uuidString, at: start, endedAt: end, detail: .sleep(durationMinutes: minutes),
            loggedByInitial: "A", dayMinutes: dayMinutes)
    }

    /// AC1 (Today): the 06:10–08:00 piece counts as night minutes, not a nap, under 19:00–08:00.
    @Test func aBackToSleepPieceCountsAsNightUnderACustomWindow() {
        let events = [
            sleep(F.at("2026-11-19", "19:30"), F.at("2026-11-20", "05:45"), dayMinutes: 345),
            sleep(F.at("2026-11-20", "06:10"), F.at("2026-11-20", "08:00")),
            sleep(F.at("2026-11-20", "11:00"), F.at("2026-11-20", "12:00")),
        ]
        let now = F.at("2026-11-20", "13:00")
        let custom = TodayRules.buildDailyTotals(events, now: now, fetchedAt: now, nightWindow: early)
        #expect(custom.nightMinutes == 345 + 110 && custom.napMinutes == 60 && custom.napCount == 1)
        let standard = TodayRules.buildDailyTotals(events, now: now, fetchedAt: now)
        #expect(standard.nightMinutes == 345 && standard.napMinutes == 170 && standard.napCount == 2)
    }

    /// A running sleep started before the custom start turns night once 19:00 passes.
    @Test func aRunningSleepTurnsNightAtTheCustomStart() {
        let fetched = F.at("2026-11-20", "18:30")
        let events = [sleep(F.at("2026-11-20", "18:30"), nil, dayMinutes: 0)]
        let before = TodayRules.buildDailyTotals(
            events, now: F.at("2026-11-20", "18:55"), fetchedAt: fetched, nightWindow: early)
        #expect(before.napCount == 1 && before.nightMinutes == 0)
        let after = TodayRules.buildDailyTotals(
            events, now: F.at("2026-11-20", "19:05"), fetchedAt: fetched, nightWindow: early)
        #expect(after.napCount == 0 && after.nightMinutes == 35)
    }
}

extension SleepPatternStatsTests {
    /// AC1 (Charts): the two pieces are one night with one waking, and no nap that morning.
    @Test func aBackToSleepPieceIsPartOfTheNightInCharts() throws {
        let sleeps = [
            F.sleep("2026-12-03", "19:30", "29:45"),
            F.sleep("2026-12-04", "06:10", "08:00"),
            F.sleep("2026-12-04", "12:00", "13:00"),
        ]
        let s = SleepPatternStats(
            sleeps: sleeps, endDate: "2026-12-05", days: 7, now: F.at("2026-12-05", "18:00"), ageDays: 200,
            nightWindow: early)
        let day = try #require(s.days.first { $0.date == "2026-12-04" })
        #expect(day.napCount == 1 && day.napMinutes == 60)
        #expect(day.nightMinutes == 345 + 110)
        let nights = try #require(s.summary?.nights)
        #expect(nights.count == 1 && nights.wakingsPerNight == 1)
        #expect(nights.medianWakeMinute == 8 * 60)

        let standard = SleepPatternStats(
            sleeps: sleeps, endDate: "2026-12-05", days: 7, now: F.at("2026-12-05", "18:00"), ageDays: 200)
        #expect(standard.days.first { $0.date == "2026-12-04" }?.napCount == 2)
    }
}

extension SleepPredictionEngineTests {
    private static let birth = "2026-06-01"
    private static let today = "2026-11-20"

    /// 14 nights of 19:30–05:45 plus a 06:10–08:00 return to sleep, and two naps.
    private static func earlyRiserDays() -> [SleepInterval] {
        F.regularDays(before: today, count: 14, naps: [("11:00", "12:00"), ("15:00", "15:45")], wake: "05:45")
            + (1...14).flatMap { back -> [SleepInterval] in
                let day = try! AppTimeZone.addDays(-back + 1, to: today)
                return back == 1 ? [] : [F.sleep(day, "06:10", "08:00")]
            }
    }

    private static func predict(_ sleeps: [SleepInterval], at now: Date, window: NightWindow) -> SleepPrediction {
        SleepPredictionEngine.predict(birthDate: birth, dueDate: nil, sleeps: sleeps, now: now, nightWindow: window)
    }

    /// AC1/AC3: the morning wake moves to 08:00 and a 06:10 sleep is the night going on.
    @Test func aCustomWindowMovesTheMorningWakeTo0800() throws {
        let sleeps = Self.earlyRiserDays() + [F.sleep(Self.today, "06:10", nil)]
        let now = F.at(Self.today, "06:30")
        let custom = Self.predict(sleeps, at: now, window: early)
        #expect(custom.state == .nightSleep)
        #expect(custom.expectedWake?.pointEstimate == F.at(Self.today, "08:00"))
    }

    /// AC3: awake at 05:50 after the night's first piece is a night waking until 08:00.
    @Test func aCustomNightWakingRecomputesAtItsEnd() throws {
        let sleeps = Self.earlyRiserDays()
        let custom = Self.predict(sleeps, at: F.at(Self.today, "05:50"), window: early)
        #expect(custom.adjustmentReasons.first == .nightWaking)
        #expect(custom.recomputeAt == F.at(Self.today, "08:00"))
        let standard = Self.predict(sleeps, at: F.at(Self.today, "06:10"), window: .default)
        #expect(standard.adjustmentReasons.first != .nightWaking)
    }

    /// AC3: an unmarked nap running before the custom start recomputes then and flips to night.
    @Test func aRunningNapTurnsNightAtTheCustomStart() throws {
        let window = NightWindow(startMinute: 21 * 60, endMinute: 9 * 60)!
        let naps = [("12:00", "13:00"), ("16:00", "17:00"), ("19:30", "20:15")]
        let history = F.regularDays(before: Self.today, count: 14, naps: naps, bedtime: "24:30", wake: "09:30")
        let day = [
            F.sleep(Self.today, "12:00", "13:00"), F.sleep(Self.today, "16:00", "17:00"),
            F.sleep(Self.today, "19:30", nil),
        ]
        let p = Self.predict(history + day, at: F.at(Self.today, "19:45"), window: window)
        try #require(p.state == .asleep)
        #expect(p.recomputeAt == F.at(Self.today, "21:00"))
        #expect(Self.predict(history + day, at: F.at(Self.today, "21:00"), window: window).state == .nightSleep)
    }

    /// Edge: a sleep started exactly at the custom start is night at once, not a 0-second nap.
    @Test func aSleepStartingAtTheCustomStartIsNightAtOnce() {
        let sleeps = Self.earlyRiserDays() + [F.sleep(Self.today, "19:00", nil)]
        #expect(Self.predict(sleeps, at: F.at(Self.today, "19:00"), window: early).state == .nightSleep)
    }

    /// D2: a waking that resumes at 06:40 merges into the night only when the window covers it.
    @Test func theMergeGuardCoversTheWindow() {
        let sleeps = [F.sleep("2026-11-19", "19:30", "29:45"), F.sleep(Self.today, "06:40", "08:00")]
        let now = SleepPredictionEngine.hours(F.at(Self.today, "09:00"))
        #expect(SleepPredictionEngine.preprocess(sleeps, now: now, zone: zone, window: early).blocks.count == 1)
        #expect(SleepPredictionEngine.preprocess(sleeps, now: now, zone: zone).blocks.count == 2)
    }
}

extension SleepLiveActivityPlannerTests {
    /// AC5: the Live Activity calls a 06:10 sleep night under the baby's 19:00–08:00 window.
    @Test func usesTheBabysNightWindow() {
        let started = F.at("2026-11-20", "06:10")
        let sleeps = [SleepInterval(start: started, end: nil)]
        func kind(_ window: NightWindow) -> SleepLiveActivityKind? {
            SleepLiveActivityPlanner.desired(
                babies: [
                    SleepLiveActivityPlanner.Baby(
                        id: UUID(), name: "Elsa", running: (UUID(), started), sleeps: sleeps, prediction: nil,
                        nightWindow: window)
                ], tracksSleep: true, showsPrediction: false, now: F.at("2026-11-20", "06:30")
            ).first?.kind
        }
        #expect(kind(early) == .night)
        #expect(kind(.default) == .nap(ordinal: 1))
    }
}

extension SleepWidgetTests {
    /// AC5: a pinned widget's night waking lasts until the baby's own window ends (08:00).
    @Test func nightWakingFollowsTheBabysWindow() {
        let sleeps = SleepFixture.regularDays(before: Self.day, count: 14, wake: "04:30")
        let baby = Self.babyInput(sleeps: sleeps, nightWindow: early)
        let snaps = Self.snapshots(
            from: SleepWidgetTimelineBuilder.buildTimeline(
                tracksSleep: true, babies: [baby], configuredBabyId: nil, selectedBabyId: baby.id,
                showsNapPrediction: true, now: SleepFixture.at(Self.day, "06:00"), zone: Self.stockholm))
        let at0730 = snaps.last { $0.date <= SleepFixture.at(Self.day, "07:30") }!
        guard case .awake(_, let waking) = at0730.status else {
            Issue.record("Expected awake at 07:30, got \(at0730.status)")
            return
        }
        #expect(waking)
        let after = snaps.first { $0.date >= SleepFixture.at(Self.day, "08:00").addingTimeInterval(1) }
        if case .awake(_, let waking)? = after?.status {
            #expect(!waking)
        } else {
            Issue.record("no entry after 08:00")
        }
    }
}
