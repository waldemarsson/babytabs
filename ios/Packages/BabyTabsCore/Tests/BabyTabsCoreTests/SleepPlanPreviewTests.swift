import Foundation
import Testing

@testable import BabyTabsCore

private let today = "2026-11-20"
private let birth = "2026-06-01"
private typealias F = SleepFixture
private let zone = AppTimeZone.defaultZone

private func predict(_ sleeps: [SleepInterval], at now: Date, _ overrides: SleepPlanOverrides = .auto)
    -> SleepPrediction
{
    SleepPredictionEngine.predict(
        birthDate: birth, dueDate: nil, sleeps: sleeps, now: now, zone: zone, overrides: overrides)
}

private func m(_ hhmm: String) -> Int {
    let p = hhmm.split(separator: ":").compactMap { Int($0) }
    return p[0] * 60 + p[1]
}

private let history = F.regularDays(before: today, count: 21)

@Suite struct SleepDayMapTests {
    @Test("awake: last night from 00:00, today's naps solid, predictions dashed")
    func awake() throws {
        let sleeps = history + [F.sleep(today, "09:00", "10:15"), F.sleep(today, "12:45", "14:00")]
        let now = F.at(today, "14:30")
        let p = predict(sleeps, at: now)
        let blocks = SleepDayMap.blocks(sleeps: sleeps, prediction: p, now: now, zone: zone)
        let logged = blocks.filter { !$0.predicted }
        #expect(
            logged == [
                DayBlock(startMinute: 0, endMinute: m("06:30"), kind: .night, predicted: false),
                DayBlock(startMinute: m("09:00"), endMinute: m("10:15"), kind: .nap, predicted: false),
                DayBlock(startMinute: m("12:45"), endMinute: m("14:00"), kind: .nap, predicted: false),
            ])
        let predicted = blocks.filter(\.predicted)
        let next = try #require(p.nextNap)
        #expect(predicted.first?.startMinute == SleepDayMap.minute(next.pointEstimate, now: now, zone: zone))
        #expect(predicted.first?.kind == .nap)
        #expect(predicted.last?.kind == .night)
        #expect(predicted.last?.endMinute == 1440)
        #expect(blocks.map(\.startMinute) == blocks.map(\.startMinute).sorted())
    }

    @Test("asleep: the running nap is solid to now, its expected wake dashed")
    func asleep() throws {
        let sleeps = history + [F.sleep(today, "09:00", nil)]
        let now = F.at(today, "09:40")
        let p = predict(sleeps, at: now)
        let blocks = SleepDayMap.blocks(sleeps: sleeps, prediction: p, now: now, zone: zone)
        #expect(blocks.contains(DayBlock(startMinute: m("09:00"), endMinute: m("09:40"), kind: .nap, predicted: false)))
        let wake = try #require(p.expectedWake)
        #expect(
            blocks.contains(
                DayBlock(
                    startMinute: m("09:40"), endMinute: SleepDayMap.minute(wake.pointEstimate, now: now, zone: zone),
                    kind: .nap, predicted: true)))
    }

    @Test("a night crossing midnight and one marked night show in the night colour")
    func nights() {
        let yesterday = try! AppTimeZone.addDays(-1, to: today)
        let sleeps = [
            SleepInterval(start: F.at(yesterday, "19:30"), end: F.at(today, "06:30")),
            SleepInterval(start: F.at(today, "17:00"), end: F.at(today, "17:30"), kind: .night),
        ]
        let now = F.at(today, "18:00")
        let blocks = SleepDayMap.blocks(sleeps: sleeps, prediction: nil, now: now, zone: zone)
        #expect(
            blocks == [
                DayBlock(startMinute: 0, endMinute: m("06:30"), kind: .night, predicted: false),
                DayBlock(startMinute: m("17:00"), endMinute: m("17:30"), kind: .night, predicted: false),
            ])
    }

    @Test("no sleeps today: only what's predicted")
    func noSleepsToday() {
        let sleeps = F.regularDays(before: try! AppTimeZone.addDays(-1, to: today), count: 5)
        let now = F.at(today, "10:00")
        #expect(SleepDayMap.blocks(sleeps: sleeps, prediction: nil, now: now, zone: zone).isEmpty)
    }

    @Test("noSleepSince: logged sleeps and whatever is still ahead")
    func noSleepSince() {
        let sleeps = history + [F.sleep(today, "09:00", "10:15")]
        let now = F.at(today, "17:45")
        let p = predict(sleeps, at: now)
        #expect(p.noSleepSince != nil)
        let blocks = SleepDayMap.blocks(sleeps: sleeps, prediction: p, now: now, zone: zone)
        #expect(blocks.filter(\.predicted).allSatisfy { $0.endMinute > m("17:45") })
        #expect(blocks.filter { !$0.predicted }.count == 2)
    }

    @Test("a DST day still spans the clock 00:00–24:00", arguments: ["2026-03-29", "2026-10-25"])
    func dst(day: String) {
        let sleeps = [SleepInterval(start: F.at(day, "13:00"), end: F.at(day, "14:00"))]
        let blocks = SleepDayMap.blocks(sleeps: sleeps, prediction: nil, now: F.at(day, "15:00"), zone: zone)
        #expect(blocks == [DayBlock(startMinute: m("13:00"), endMinute: m("14:00"), kind: .nap, predicted: false)])
    }

    @Test("only sleeps overlapping today up to now: edges excluded, sub-minute kept as zero width")
    func todayOnly() throws {
        let (dayStart, _) = try AppTimeZone.dayRange(today, in: zone)
        let yesterday = try AppTimeZone.addDays(-1, to: today)
        let sleeps = [
            SleepInterval(start: F.at(yesterday, "20:00"), end: dayStart),  // ends exactly at 00:00
            SleepInterval(start: F.at(today, "09:00"), end: F.at(today, "09:00").addingTimeInterval(20)),
            SleepInterval(start: F.at(today, "11:00"), end: F.at(today, "11:30")),  // starts after now
        ]
        let blocks = SleepDayMap.blocks(sleeps: sleeps, prediction: nil, now: F.at(today, "10:00"), zone: zone)
        #expect(blocks == [DayBlock(startMinute: m("09:00"), endMinute: m("09:00"), kind: .nap, predicted: false)])
    }

    @Test("a sleep running past midnight is clamped to 24:00 and tomorrow's is left out")
    func endOfDay() throws {
        let (_, dayEnd) = try AppTimeZone.dayRange(today, in: zone)
        let tomorrow = try AppTimeZone.addDays(1, to: today)
        let sleeps = [
            SleepInterval(start: F.at(today, "23:00"), end: F.at(tomorrow, "01:00")),
            SleepInterval(start: dayEnd, end: F.at(tomorrow, "02:00")),  // starts exactly at tomorrow
        ]
        let now = F.at(tomorrow, "03:00")
        // `now` is tomorrow: the strip is tomorrow's, so only the overnight part after 00:00 shows.
        let blocks = SleepDayMap.blocks(sleeps: sleeps, prediction: nil, now: now, zone: zone)
        #expect(blocks.map(\.startMinute) == [0, 0])
        #expect(blocks.map(\.endMinute).sorted() == [m("01:00"), m("02:00")])
        let todays = SleepDayMap.blocks(sleeps: sleeps, prediction: nil, now: F.at(today, "23:59"), zone: zone)
        #expect(todays == [DayBlock(startMinute: m("23:00"), endMinute: m("23:59"), kind: .night, predicted: false)])
    }
}

@Suite struct SleepPlanCompareTests {
    @Test("auto with A naps compares A − 1; a fixed count compares auto, keeping the bedtime hint")
    func alternatives() {
        let now = F.at(today, "07:00")
        let auto = predict(history, at: now)
        #expect(auto.plannedNapsToday == 3)
        #expect(SleepPlanCompare.alternative(to: .auto, prediction: auto) == .init(napCount: 2))
        let hinted = SleepPlanOverrides(napCount: 2, bedtimeMinute: 19 * 60)
        #expect(
            SleepPlanCompare.alternative(to: hinted, prediction: predict(history, at: now, hinted))
                == .init(bedtimeMinute: 19 * 60))
    }

    @Test("no alternative when A − 1 is below the naps done or below 1")
    func noAlternative() {
        let sleeps =
            history + [
                F.sleep(today, "09:00", "10:15"), F.sleep(today, "12:45", "14:00"), F.sleep(today, "16:30", "17:00"),
            ]
        let p = predict(sleeps, at: F.at(today, "17:15"))
        #expect(p.plannedNapsToday == 3)
        #expect(SleepPlanCompare.alternative(to: .auto, prediction: p) == nil)
    }

    @Test("hidden at night, with insufficient data and under noSleepSince")
    func hidden() {
        let night = predict(history + [F.sleep(today, "19:30", nil)], at: F.at(today, "21:00"))
        #expect(SleepPlanCompare.alternative(to: .init(napCount: 2), prediction: night) == nil)
        #expect(SleepPlanCompare.alternative(to: .auto, prediction: predict([], at: F.at(today, "10:00"))) == nil)
        let stale = predict(history + [F.sleep(today, "09:00", "10:15")], at: F.at(today, "17:45"))
        #expect(SleepPlanCompare.alternative(to: .init(napCount: 2), prediction: stale) == nil)
    }

    @Test("summary: next nap (awake) or wake (asleep), naps still ahead, bedtime")
    func summaries() {
        let awake = predict(history, at: F.at(today, "07:00"))
        #expect(
            SleepPlanCompare.summary(awake)
                == SleepPlanSummary(
                    next: awake.nextNap?.pointEstimate, nextIsWake: false, moreNaps: 3,
                    bedtime: awake.projectedBedtime?.pointEstimate))
        let asleep = predict(history + [F.sleep(today, "09:00", nil)], at: F.at(today, "09:30"))
        #expect(
            SleepPlanCompare.summary(asleep)
                == SleepPlanSummary(
                    next: asleep.expectedWake?.pointEstimate, nextIsWake: true, moreNaps: 2,
                    bedtime: asleep.projectedBedtime?.pointEstimate))
    }
}

@Suite struct SleepWhatIfTests {
    private let sleeps = history + [F.sleep(today, "09:00", nil)]
    private let now = F.at(today, "09:40")

    private func preview(_ offset: Int, _ current: SleepPrediction? = nil) -> SleepWhatIf? {
        SleepWhatIf.preview(
            birthDate: birth, dueDate: nil, sleeps: sleeps, current: current ?? predict(sleeps, at: now), now: now,
            offsetMinutes: offset, overrides: .auto, zone: zone)
    }

    @Test("now / +15m / +30m: wake time, nap length, next nap and bedtime shift")
    func offsets() throws {
        let current = predict(sleeps, at: now)
        for offset in SleepWhatIf.offsets {
            let p = try #require(preview(offset, current))
            #expect(p.wakes == now.addingTimeInterval(Double(offset) * 60))
            #expect(p.napMinutes == 40 + offset)
            let ended =
                history + [SleepInterval(start: F.at(today, "09:00"), end: p.wakes)]
            let expected = predict(ended, at: p.wakes)
            #expect(p.nextNap == expected.nextNap)
            #expect(p.bedtime == expected.projectedBedtime)
            let shift = Int(
                (expected.projectedBedtime!.pointEstimate.timeIntervalSince(current.projectedBedtime!.pointEstimate)
                    / 60).rounded())
            #expect(p.bedtimeShiftMinutes == (abs(shift) <= 5 ? 0 : shift))
        }
    }

    @Test("only for a running nap: nil while awake and during night sleep")
    func onlyRunningNap() {
        let awakeSleeps = history + [F.sleep(today, "09:00", "10:00")]
        let awake = predict(awakeSleeps, at: F.at(today, "10:30"))
        #expect(
            SleepWhatIf.preview(
                birthDate: birth, dueDate: nil, sleeps: awakeSleeps, current: awake, now: F.at(today, "10:30"),
                offsetMinutes: 15, overrides: .auto, zone: zone) == nil)
        let nightSleeps = history + [F.sleep(today, "19:30", nil)]
        let night = predict(nightSleeps, at: F.at(today, "21:00"))
        #expect(
            SleepWhatIf.preview(
                birthDate: birth, dueDate: nil, sleeps: nightSleeps, current: night, now: F.at(today, "21:00"),
                offsetMinutes: 15, overrides: .auto, zone: zone) == nil)
    }
}
