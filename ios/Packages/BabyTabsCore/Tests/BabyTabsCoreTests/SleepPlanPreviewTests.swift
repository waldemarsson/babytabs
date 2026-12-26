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

private func strip(_ sleeps: [SleepInterval], at now: Date, _ prediction: SleepPrediction? = nil) -> SleepPlanStrip {
    let day = BabyDays(sleeps: sleeps, now: now, predicted: prediction?.state, zone: zone).current
    return SleepPlanStrip(sleeps: sleeps, day: day, prediction: prediction, now: now, zone: zone)
}

/// A prediction that only expects `bedtime` (and `wake`).
private func plan(_ state: SleepPredictionState, bedtime: Date? = nil, wake: Date? = nil, now: Date) -> SleepPrediction
{
    let window = { (at: Date) in PredictedTimeWindow(windowStart: at, pointEstimate: at, windowEnd: at) }
    return SleepPrediction(
        state: state, confidence: .high, sampleDays: 21, adjustmentReasons: [], expectedWake: wake.map(window),
        remainingNaps: [], projectedBedtime: bedtime.map(window), generatedAt: now)
}

/// SWF-180: the strip from evening to evening. Block minutes count from the strip's start.
@Suite struct SleepPlanStripTests {
    private let yesterday = "2026-11-19"

    @Test("the example: from 19:00 on to the hour after bedtime, one night, dashed naps and bedtime")
    func example() throws {
        let sleeps = history + [F.sleep(today, "09:00", "10:15")]
        let now = F.at(today, "12:00")
        let p = predict(sleeps, at: now)
        let s = strip(sleeps, at: now, p)
        #expect(s.startMinute == m("19:00"))
        // Bedtime around 19:30: the strip runs on to 20:00.
        #expect(s.length == 25 * 60)
        #expect(s.now == 17 * 60)
        #expect(s.labels.map(\.clock) == [m("19:00"), m("01:00"), m("07:00"), m("13:00"), m("19:00")])
        #expect(s.labels.map(\.minute) == [0, 360, 720, 1080, 1440])
        #expect(
            s.blocks.filter { !$0.predicted } == [
                DayBlock(startMinute: 30, endMinute: 11 * 60 + 30, kind: .night, predicted: false),
                DayBlock(startMinute: 14 * 60, endMinute: 15 * 60 + 15, kind: .nap, predicted: false),
            ])
        #expect(s.nightLabelIndex == 0)
        let naps = [try #require(p.nextNap)] + p.remainingNaps
        let expected = s.blocks.filter(\.predicted)
        #expect(expected.map(\.kind) == naps.map { _ in .nap } + [.night])
        for (block, nap) in zip(expected, naps) {
            #expect(block.startMinute == Int(nap.pointEstimate.timeIntervalSince(F.at(yesterday, "19:00")) / 60))
            #expect(block.endMinute - block.startMinute == nap.usualMinutes)
        }
        #expect(expected.last?.endMinute == s.length)
    }

    @Test("24 hours when neither now nor bedtime is later")
    func aDay() {
        let now = F.at(today, "12:00")
        let s = strip(history, at: now, plan(.awake, bedtime: F.at(today, "18:40"), now: now))
        #expect(s.length == 1440)
        #expect(s.blocks.last == DayBlock(startMinute: 1420, endMinute: 1440, kind: .night, predicted: true))
        // On the hour, the strip still leaves room to see it.
        #expect(strip(history, at: now, plan(.awake, bedtime: F.at(today, "19:00"), now: now)).length == 1500)
    }

    @Test("a night with wakings is a block a piece, and only the widest is labelled")
    func splitNight() {
        let sleeps = [
            SleepInterval(start: F.at(yesterday, "19:30"), end: F.at(today, "00:30")),
            SleepInterval(start: F.at(today, "00:50"), end: F.at(today, "03:10")),
            SleepInterval(start: F.at(today, "03:30"), end: F.at(today, "06:30")),
        ]
        let s = strip(sleeps, at: F.at(today, "08:00"))
        #expect(s.blocks.map(\.startMinute) == [30, 350, 510])
        #expect(s.blocks.map(\.endMinute) == [330, 490, 690])
        #expect(s.blocks.allSatisfy { $0.kind == .night && !$0.predicted })
        #expect(s.nightLabelIndex == 0)
    }

    @Test("no night logged: the strip starts with the night window, and nothing is labelled")
    func unloggedNight() {
        let sleeps = F.regularDays(before: yesterday, count: 5) + [F.sleep(today, "09:00", "10:15")]
        let s = strip(sleeps, at: F.at(today, "12:00"))
        #expect(s.startMinute == m("22:00") && s.length == 1440)
        #expect(s.blocks == [DayBlock(startMinute: 660, endMinute: 735, kind: .nap, predicted: false)])
        #expect(s.nightLabelIndex == nil)
    }

    @Test("a bedtime at 00:40, expected and logged")
    func lateBedtime() {
        let now = F.at(today, "23:30")
        let expected = strip(history, at: now, plan(.awake, bedtime: F.at(today, "24:40"), now: now))
        #expect(expected.startMinute == m("19:00") && expected.length == 30 * 60)
        #expect(expected.labels.last?.clock == m("01:00"))
        #expect(expected.blocks.last == DayBlock(startMinute: 1780, endMinute: 1800, kind: .night, predicted: true))

        let logged = strip([F.sleep(today, "00:40", "07:00")], at: F.at(today, "10:00"))
        #expect(logged.startMinute == 0 && logged.length == 1440)
        #expect(logged.blocks == [DayBlock(startMinute: 40, endMinute: 420, kind: .night, predicted: false)])
    }

    @Test("still up at 22:30: the day that began last evening runs on to 23:00")
    func stillUp() {
        let sleeps = history + F.typicalNaps.map { F.sleep(today, $0.0, $0.1) }
        let now = F.at(today, "22:30")
        let s = strip(sleeps, at: now, predict(sleeps, at: now))
        #expect(s.startMinute == m("19:00") && s.length == 28 * 60 && s.now == 27 * 60 + 30)
        #expect(s.blocks.count == 4 && s.blocks.allSatisfy { !$0.predicted })
    }

    @Test("03:00 in the night, asleep or awake: solid to now or to the waking, dashed to the morning wake")
    func inTheNight() {
        let now = F.at(today, "03:00")
        let before = F.regularDays(before: yesterday, count: 14)
        let wake = F.at(today, "06:30")
        let dashed = DayBlock(startMinute: 480, endMinute: 690, kind: .night, predicted: true)
        let asleep = strip(
            before + [SleepInterval(start: F.at(yesterday, "19:30"), end: nil)], at: now,
            plan(.nightSleep, wake: wake, now: now))
        #expect(asleep.blocks == [DayBlock(startMinute: 30, endMinute: 480, kind: .night, predicted: false), dashed])
        let awake = strip(
            before + [SleepInterval(start: F.at(yesterday, "19:30"), end: F.at(today, "02:00"))], at: now,
            plan(.awake, wake: wake, now: now))
        #expect(awake.blocks == [DayBlock(startMinute: 30, endMinute: 420, kind: .night, predicted: false), dashed])
        #expect(asleep.length == 1440 && awake.length == 1440)
    }

    @Test("a running nap: solid up to now, dashed to the expected wake")
    func runningNap() throws {
        let sleeps = history + [F.sleep(today, "09:00", nil)]
        let now = F.at(today, "09:40")
        let p = predict(sleeps, at: now)
        let wake = try #require(p.expectedWake).pointEstimate
        let s = strip(sleeps, at: now, p)
        #expect(s.blocks[1] == DayBlock(startMinute: 840, endMinute: 880, kind: .nap, predicted: false))
        #expect(
            s.blocks[2]
                == DayBlock(
                    startMinute: 880, endMinute: 880 + Int(wake.timeIntervalSince(now) / 60), kind: .nap,
                    predicted: true))
    }

    @Test("a time change moves nothing", arguments: ["2026-03-29", "2026-10-25"])
    func timeChange(day: String) throws {
        let before = try AppTimeZone.addDays(-1, to: day)
        let sleeps = [
            SleepInterval(start: F.at(before, "19:30"), end: F.at(day, "06:30")), F.sleep(day, "09:00", "10:15"),
        ]
        let now = F.at(day, "12:00")
        let s = strip(sleeps, at: now, plan(.awake, bedtime: F.at(day, "19:35"), now: now))
        #expect(s.startMinute == m("19:00") && s.length == 1500 && s.now == 1020)
        #expect(
            s.blocks == [
                DayBlock(startMinute: 30, endMinute: 690, kind: .night, predicted: false),
                DayBlock(startMinute: 840, endMinute: 915, kind: .nap, predicted: false),
                DayBlock(startMinute: 1475, endMinute: 1500, kind: .night, predicted: true),
            ])
    }

    @Test("only the day's own sleeps: not the nap before bedtime, nor one that starts after now")
    func ownSleeps() {
        let sleeps = [
            F.sleep(yesterday, "19:00", "19:20"),
            SleepInterval(start: F.at(yesterday, "19:30"), end: F.at(today, "06:30")),
            SleepInterval(start: F.at(today, "09:00"), end: F.at(today, "09:00").addingTimeInterval(20)),
            F.sleep(today, "11:00", "11:30"),
        ]
        // A sleep under a minute keeps a zero-width block (drawn 3 pt wide).
        #expect(strip(sleeps, at: F.at(today, "10:00")).blocks.map(\.startMinute) == [30, 840])
    }
}

/// SWF-180: predicted times on 5-minute marks.
@Suite struct SleepPredictionRoundingTests {
    private func at(_ clock: String, _ seconds: Double = 0) -> Date { F.at(today, clock).addingTimeInterval(seconds) }

    private func rounded(
        nap: (String, String, String)? = nil, wake: (Date, Date, Date)? = nil, recomputeAt: Date? = nil, now: Date
    ) -> SleepPrediction {
        SleepPrediction(
            state: wake == nil ? .awake : .asleep, confidence: .high, sampleDays: 21, adjustmentReasons: [],
            nextNap: nap.map {
                PredictedNap(
                    windowStart: at($0.0), pointEstimate: at($0.1), windowEnd: at($0.2), durationMinMinutes: 33,
                    durationMedianMinutes: 73, durationMaxMinutes: 81)
            },
            expectedWake: wake.map { PredictedTimeWindow(windowStart: $0.0, pointEstimate: $0.1, windowEnd: $0.2) },
            remainingNaps: [], generatedAt: now, recomputeAt: recomputeAt
        ).onFiveMinutes()
    }

    @Test("to the nearest mark, and a nap's usual length too")
    func nearest() throws {
        let nap = try #require(rounded(nap: ("12:33", "12:42", "12:58"), now: at("12:00")).nextNap)
        #expect(nap.windowStart == at("12:35") && nap.pointEstimate == at("12:40") && nap.windowEnd == at("13:00"))
        #expect(nap.durationMedianMinutes == 73 && nap.usualMinutes == 75)
    }

    @Test("an open window stays open; before it opens, its rounded start holds until predicting again")
    func openWindow() throws {
        let window = ("12:33", "12:42", "12:58")
        let before = rounded(nap: window, recomputeAt: at("13:58"), now: at("12:32"))
        #expect(before.nextNap?.windowStart == at("12:35"))
        #expect(before.recomputeAt == at("12:33"))
        let open = rounded(nap: window, recomputeAt: at("13:58"), now: at("12:33", 1))
        #expect(open.nextNap?.windowStart == at("12:30"))
        #expect(open.recomputeAt == at("13:58"))
        // Also once its nearest mark has passed: the start never moves back.
        #expect(rounded(nap: window, now: at("12:50")).nextNap?.windowStart == at("12:30"))
        // A start that rounds down needs no extra run.
        #expect(
            rounded(nap: ("12:32", "12:42", "12:58"), recomputeAt: at("13:58"), now: at("12:00")).recomputeAt
                == at("13:58"))
    }

    @Test("the expected wake is never earlier than now, nor after its window's end")
    func wakeAtNow() throws {
        let now = at("13:56")
        // The engine moves a passed start and wake to now.
        let late = try #require(rounded(wake: (now, now, now), now: now).expectedWake)
        #expect(late.windowStart == at("13:55") && late.pointEstimate == at("14:00") && late.windowEnd == at("14:00"))
        // 13:57 is ahead, but its nearest mark has passed.
        let soon = try #require(rounded(wake: (now, at("13:57"), at("14:11")), now: now).expectedWake)
        #expect(soon.pointEstimate == at("14:00") && soon.windowEnd == at("14:10"))
        let onTheMark = try #require(
            rounded(wake: (at("13:55"), at("13:55"), at("13:55")), now: at("13:55")).expectedWake)
        #expect(onTheMark.pointEstimate == at("13:55"))
    }

    @Test("Today predicts again once the expected wake has passed")
    func refreshAfterTheWake() {
        let p = rounded(wake: (at("13:40"), at("13:53"), at("14:10")), recomputeAt: at("22:00"), now: at("13:20"))
        #expect(p.recomputeAt == at("22:00") && p.refreshAt == at("13:55"))
    }

    @Test("awake: the times shown hold until recomputeAt, so every surface shows the same ones")
    func holdsUntilRecompute() throws {
        let shown = { (p: SleepPrediction) in
            [
                p.nextNap?.windowStart, p.nextNap?.windowEnd, p.projectedBedtime?.windowStart,
                p.projectedBedtime?.windowEnd,
            ]
        }
        let sleeps = history + [F.sleep(today, "09:00", "10:17")]
        var now = at("10:20")
        while now < at("16:00") {
            let p = predict(sleeps, at: now)
            let next = try #require(p.recomputeAt)
            #expect(shown(predict(sleeps, at: next.addingTimeInterval(-1))) == shown(p), "\(now)")
            now = next.addingTimeInterval(1)
        }
    }

    @Test("through a day, asleep and awake: on a mark, an open window is open, no wake before now")
    func throughADay() {
        func onMark(_ date: Date) -> Bool {
            date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 300) == 0
        }
        let nap = [F.sleep(today, "09:00", "10:17")]
        for minute in stride(from: 6 * 60 + 40, through: 26 * 60, by: 23) {
            let now = at(String(format: "%02d:%02d", minute / 60, minute % 60), 13)
            for sleeps in [
                history + nap, history + [F.sleep(today, "06:35", nil)],
                history + nap + [F.sleep(today, "19:41", nil)],
            ] {
                let exact = SleepPredictionEngine.predictExact(
                    birthDate: birth, dueDate: nil, sleeps: sleeps, now: now, zone: zone)
                let p = predict(sleeps, at: now)
                let starts = { (p: SleepPrediction) -> [Date] in
                    [p.expectedWake?.windowStart, p.nextNap?.windowStart, p.projectedBedtime?.windowStart]
                        .compactMap { $0 } + p.remainingNaps.map(\.windowStart)
                }
                #expect(starts(p).allSatisfy(onMark), "\(now)")
                for (raw, mark) in zip(starts(exact), starts(p)) where raw <= now { #expect(mark <= now, "\(now)") }
                if let wake = p.expectedWake {
                    #expect(wake.pointEstimate >= now && wake.windowEnd >= wake.pointEstimate, "\(now)")
                    #expect(onMark(wake.pointEstimate) && onMark(wake.windowEnd))
                }
            }
        }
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
            #expect(p.bedtimeShiftMinutes == shift)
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
