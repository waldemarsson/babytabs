import BabyTabsCore
import Foundation
import Testing

@testable import BabyTabs

private let en = TodayFormat(language: "en")
private let sv = TodayFormat(language: "sv")
private func at(_ hhmm: String) -> Date { SleepFixture.at("2026-11-20", hhmm) }

private let nap = PredictedNap(
    windowStart: at("12:30"), pointEstimate: at("12:45"), windowEnd: at("13:00"),
    durationMinMinutes: 45, durationMedianMinutes: 70, durationMaxMinutes: 85)

@Suite struct SleepPlanFormatTests {
    @Test("a window is two Stockholm clock times")
    func window() {
        #expect(en.timeWindow(nap.windowStart, nap.windowEnd) == "12:30–13:00")
        #expect(en.timeWindow(at("10:15"), at("10:15")) == "10:15")
    }

    @Test("the leap note names the leap, under way or days away (SWF-71 AC6)")
    func leapNote() {
        let tail = " Naps are often shorter for a while; the plan follows what you log."
        #expect(en.sleepPlanLeapNote(.underWay(leap: 4)) == "Leap 4 is under way." + tail)
        #expect(en.sleepPlanLeapNote(.startsIn(leap: 5, days: 12)) == "Leap 5 starts in about 12 days." + tail)
        #expect(en.sleepPlanLeapNote(.startsIn(leap: 5, days: 1)) == "Leap 5 starts tomorrow." + tail)
        let svTail = " Tupplurarna blir ofta kortare ett tag; planen följer det du loggar."
        #expect(sv.sleepPlanLeapNote(.underWay(leap: 4)) == "Språng 4 pågår." + svTail)
        #expect(sv.sleepPlanLeapNote(.startsIn(leap: 5, days: 12)) == "Språng 5 börjar om cirka 12 dagar." + svTail)
        #expect(sv.sleepPlanLeapNote(.startsIn(leap: 5, days: 1)) == "Språng 5 börjar i morgon." + svTail)
    }

    @Test("the Display & time footer names the zone times use (SWF-71 AC7)")
    func timeZoneFooter() {
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!
        #expect(en.timeZoneFooter(followsDevice: false, device: tokyo) == "Times use Stockholm time.")
        #expect(en.timeZoneFooter(followsDevice: true, device: tokyo) == "Times use this iPhone's time zone (Tokyo).")
        #expect(sv.timeZoneFooter(followsDevice: false, device: tokyo) == "Tiderna är i Stockholmstid.")
        #expect(
            sv.timeZoneFooter(followsDevice: true, device: tokyo) == "Tiderna följer den här iPhonens tidszon (Tokyo).")
    }

    @Test(
        "the window status is calm: before, open, then past",
        arguments: [
            ("12:00", "In\u{00A0}30\u{00A0}min", "Om\u{00A0}30\u{00A0}min"),
            ("12:40", "Window open", "Fönstret är öppet"),
            ("13:20", "Past typical window", "Efter det vanliga fönstret"),
        ])
    func status(now: String, english: String, swedish: String) {
        #expect(en.windowStatus(nap.windowStart, nap.windowEnd, now: at(now)) == english)
        #expect(sv.windowStatus(nap.windowStart, nap.windowEnd, now: at(now)) == swedish)
    }

    @Test("the most specific reason wins")
    func reason() {
        #expect(en.sleepReason([.learningBaseline, .shortPreviousNap]) == "Earlier after a short nap")
        #expect(sv.sleepReason([.bedtimeGuardrail]) == "Tidigare läggning i stället för en sen tupplur")
        #expect(en.sleepReason([.typicalPattern]) == "Follows the usual pattern")
        #expect(en.sleepReason([.learningBaseline]) == "Still learning – based on age")
    }

    @Test("model status")
    func model() {
        #expect(en.confidence(.high) == "High")
        #expect(sv.confidence(.low) == "Låg")
        #expect(en.sampleDays(21) == "21 days of logs")
        #expect(sv.accuracy(14) == "±14 min")
        #expect(sv.accuracy(nil) == "För få loggar än")
    }

    @Test("under \"Why these times?\": the days of logs, and the accuracy once there is a figure")
    func basis() {
        func p(_ days: Int, _ accuracy: Int?) -> SleepPrediction {
            SleepPrediction(
                state: .awake, confidence: .high, sampleDays: days, rollingMaeMinutes: accuracy, adjustmentReasons: [],
                remainingNaps: [], generatedAt: at("12:00"))
        }
        #expect(en.sleepPlanBasis(p(20, 7)) == "Based on 20 days of logs. Usually within 7 min.")
        #expect(sv.sleepPlanBasis(p(20, 7)) == "Bygger på 20 dagar med loggar. Stämmer oftast inom 7 min.")
        #expect(en.sleepPlanBasis(p(1, nil)) == "Based on 1 day of logs.")
        #expect(sv.sleepPlanBasis(p(1, nil)) == "Bygger på 1 dag med loggar.")
    }
}

// The Sleep plan sheet's figures and lines, in every state (SWF-62, SWF-180).
@Suite struct SleepPlanLinesTests {
    private let later = PredictedNap(
        windowStart: at("15:30"), pointEstimate: at("15:45"), windowEnd: at("16:00"),
        durationMinMinutes: 30, durationMedianMinutes: 33, durationMaxMinutes: 40)
    private let bedtime = PredictedTimeWindow(
        windowStart: at("19:00"), pointEstimate: at("19:15"), windowEnd: at("19:30"))
    private let wake = PredictedTimeWindow(windowStart: at("06:15"), pointEstimate: at("06:30"), windowEnd: at("06:45"))
    private let day = BabyDay(date: "2026-11-20", start: SleepFixture.at("2026-11-19", "19:30"))
    private let tonight = BabyDay(
        date: "2026-11-20", start: SleepFixture.at("2026-11-19", "19:30"), isTonight: true)

    private func prediction(
        _ state: SleepPredictionState, next: PredictedNap? = nil, remaining: [PredictedNap] = [],
        wake: PredictedTimeWindow? = nil, bedtime: PredictedTimeWindow? = nil, noSleepSince: Date? = nil
    ) -> SleepPrediction {
        SleepPrediction(
            state: state, confidence: .high, sampleDays: 21, rollingMaeMinutes: 12, adjustmentReasons: [],
            nextNap: next,
            expectedWake: wake, remainingNaps: remaining, projectedBedtime: bedtime, generatedAt: at("10:30"),
            noSleepSince: noSleepSince)
    }

    private func slept(naps: Int, _ day: BabyDay? = nil, asleepSince: Date? = nil) -> DaySleep {
        DaySleep(
            day: day ?? self.day,
            totals: DailyTotals(
                sleepMinutes: 660 + naps * 75, sleepCount: 1 + naps, nightMinutes: 660, napMinutes: naps * 75,
                napCount: naps),
            asleepSince: asleepSince)
    }

    /// "title | detail | value" per line.
    private func rows(_ format: TodayFormat, _ p: SleepPrediction, _ sleep: DaySleep?) -> [String] {
        format.sleepPlanLines(p, daySleep: sleep).map { "\($0.title) | \($0.detail ?? "") | \($0.value)" }
    }

    @Test("awake: the naps left, numbered on from the day's count, then bedtime")
    func restOfTheDay() {
        let p = prediction(.awake, next: nap, remaining: [later], bedtime: bedtime)
        #expect(en.sleepPlanHeading(p) == "Rest of today" && sv.sleepPlanHeading(p) == "Resten av dagen")
        #expect(
            rows(en, p, slept(naps: 1)) == [
                "Nap 2 | About 1h 10m | 12:30–13:00", "Nap 3 | About 35 min | 15:30–16:00", "Bedtime |  | 19:00–19:30",
            ])
        #expect(
            rows(sv, p, slept(naps: 1)) == [
                "Tupplur 2 | Ungefär 1 h 10 min | 12:30–13:00", "Tupplur 3 | Ungefär 35 min | 15:30–16:00",
                "Läggdags |  | 19:00–19:30",
            ])
        #expect(rows(en, p, slept(naps: 0)).first?.hasPrefix("Nap 1 ") == true)
        #expect(
            en.sleepPlanLines(p, daySleep: slept(naps: 1)).map(\.id) == [
                "sleepPlanNap-0", "sleepPlanNap-1", "sleepPlanBedtime",
            ])
    }

    @Test("a running nap: when it wakes, then the naps after it, which it counts toward")
    func asleep() {
        let napWake = PredictedTimeWindow(windowStart: at("13:40"), pointEstimate: at("13:55"), windowEnd: at("14:10"))
        let p = prediction(.asleep, remaining: [later], wake: napWake, bedtime: bedtime)
        let sleep = slept(naps: 2, asleepSince: at("12:40"))
        #expect(en.sleepPlanHeading(p) == "Rest of today")
        #expect(
            rows(en, p, sleep) == [
                "Wakes | Asleep since 12:40 | around 13:55", "Nap 3 | About 35 min | 15:30–16:00",
                "Bedtime |  | 19:00–19:30",
            ])
        #expect(rows(sv, p, sleep).first == "Vaknar | Sover sedan 12:40 | runt 13:55")
    }

    @Test("at night: the morning wake, asleep or awake")
    func night() {
        let asleep = prediction(.nightSleep, wake: wake)
        let sleep = slept(naps: 0, tonight, asleepSince: day.start)
        #expect(en.sleepPlanHeading(asleep) == "Tonight" && sv.sleepPlanHeading(asleep) == "I natt")
        #expect(rows(en, asleep, sleep) == ["Wakes | Asleep since 19:30 | around 06:30"])
        let waking = prediction(.awake, wake: wake)
        #expect(en.sleepPlanHeading(waking) == "Tonight")
        #expect(rows(en, waking, slept(naps: 0, tonight)) == ["Morning wake |  | around 06:30"])
        #expect(rows(sv, waking, slept(naps: 0, tonight)) == ["Morgonuppvaknande |  | runt 06:30"])
    }

    @Test("no sleep logged for hours: the notice, no \"No more naps\", and only what is still ahead")
    func notice() {
        let p = prediction(.awake, noSleepSince: at("10:15"))
        #expect(rows(en, p, slept(naps: 1)) == ["No sleep logged since 10:15 |  | "])
        #expect(rows(sv, p, slept(naps: 1)) == ["Ingen sömn loggad sedan 10:15 |  | "])
    }

    @Test("awake with nothing left: no more naps today")
    func nothingLeft() {
        #expect(rows(en, prediction(.awake), slept(naps: 3)) == ["No more naps today |  | "])
        #expect(
            en.sleepPlanLines(prediction(.awake, bedtime: bedtime), daySleep: slept(naps: 3)).map(\.id) == [
                "sleepPlanNoNaps", "sleepPlanBedtime",
            ])
    }

    @Test("the three figures are the Sleep card's: the day, the night going on, and no night logged")
    func figures() {
        func stats(_ format: TodayFormat, _ sleep: DaySleep) -> [String] {
            format.sleepPlanStats(sleep).map { "\($0.label) \($0.value)" }
        }
        #expect(stats(en, slept(naps: 1)) == ["Last night 11h", "1 nap 1h 15m", "Since bedtime 12h 15m"])
        #expect(stats(sv, slept(naps: 1)) == ["I natt 11 h", "1 tupplur 1 h 15 min", "Sedan läggdags 12 h 15 min"])
        var night = slept(naps: 0, tonight, asleepSince: at("00:50"))
        night.totals = DailyTotals(
            sleepMinutes: 430, sleepCount: 2, nightMinutes: 430, longestStretchMinutes: 300)
        #expect(stats(en, night) == ["Tonight 7h 10m", "Waking 1", "Longest stretch 5h"])
        night.asleepSince = nil
        #expect(stats(en, night)[1] == "Wakings 2")
        #expect(stats(sv, night)[0] == "I natt 7 h 10 min")
        let unlogged = DaySleep(
            day: BabyDay(date: "2026-11-20", start: SleepFixture.at("2026-11-19", "22:00"), hasBedtime: false),
            totals: DailyTotals(sleepMinutes: 75, sleepCount: 1, napMinutes: 75, napCount: 1))
        #expect(stats(en, unlogged) == ["Last night —", "1 nap 1h 15m", "Since 22:00 1h 15m"])
    }

    @Test("a late short nap gives the bedtime-guardrail reason")
    func bedtimeGuardrailReason() {
        #expect(en.sleepReason([.bedtimeGuardrail, .shortPreviousNap]) == "Earlier bedtime instead of a late nap")
    }
}

/// SWF-72: the visual day, What-if and controls copy.
@Suite struct SleepPlanDayFormatTests {
    @Test("the day strip reads as one sentence for VoiceOver")
    func dayStripLabel() {
        let awake = SleepPrediction(
            state: .awake, confidence: .high, sampleDays: 14, adjustmentReasons: [], nextNap: nap, remainingNaps: [],
            projectedBedtime: PredictedTimeWindow(
                windowStart: at("19:15"), pointEstimate: at("19:30"), windowEnd: at("19:45")),
            generatedAt: at("10:00"))
        let slept = DaySleep(
            day: BabyDay(date: "2026-11-20", start: at("00:00")),
            totals: DailyTotals(sleepMinutes: 735, sleepCount: 3, napCount: 2))
        var unlogged = slept
        unlogged.day = BabyDay(date: "2026-11-20", start: at("22:00"), hasBedtime: false)
        #expect(
            en.sleepPlanDayLabel(awake, daySleep: slept)
                == "Slept 12h 15m since bedtime. Nap 3 12:45. Bedtime 19:30.")
        #expect(
            en.sleepPlanDayLabel(awake, daySleep: unlogged)
                == "Slept 12h 15m since 22:00. Nap 3 12:45. Bedtime 19:30.")
        #expect(
            sv.sleepPlanDayLabel(awake, daySleep: slept)
                == "Sovit 12 h 15 min sedan läggdags. Tupplur 3 12:45. Läggdags 19:30.")
        // No sleep logged for hours: the naps still ahead are only in `remainingNaps`.
        var overdue = awake
        overdue.nextNap = nil
        overdue.remainingNaps = [nap]
        #expect(
            en.sleepPlanDayLabel(overdue, daySleep: slept)
                == "Slept 12h 15m since bedtime. Nap 3 12:45. Bedtime 19:30.")
        var asleep = awake
        asleep.state = .asleep
        asleep.nextNap = nil
        asleep.expectedWake = PredictedTimeWindow(
            windowStart: at("12:30"), pointEstimate: at("12:40"), windowEnd: at("13:00"))
        #expect(en.sleepPlanDayLabel(asleep, daySleep: nil) == "Expected wake 12:40. Bedtime 19:30.")
        // Awake in the night: the morning wake is next.
        asleep.state = .awake
        asleep.projectedBedtime = nil
        #expect(en.sleepPlanDayLabel(asleep, daySleep: slept) == "Slept 12h 15m since bedtime. Expected wake 12:40.")
    }

    @Test("the nap picker's Auto and the What-if choices")
    func choices() {
        #expect(en.autoNapCount(3) == "Auto (3)" && sv.autoNapCount(3) == "Auto (3)")
        #expect(en.autoNapCount(nil) == "Auto")
        #expect(SleepWhatIf.offsets.map(en.whatIfOffset) == ["now", "in 15 min", "in 30 min"])
        #expect(SleepWhatIf.offsets.map(sv.whatIfOffset) == ["nu", "om 15 min", "om 30 min"])
    }

    @Test("What-if rows: wake and nap length, next nap or none, bedtime shift")
    func whatIf() {
        let bed = PredictedTimeWindow(windowStart: at("19:15"), pointEstimate: at("19:30"), windowEnd: at("19:45"))
        let preview = SleepWhatIf(
            wakes: at("10:15"), napMinutes: 75, nextNap: nap, bedtime: bed, bedtimeShiftMinutes: 0)
        // The running nap is the day's second.
        let sleep = DaySleep(day: BabyDay(date: "2026-11-20", start: at("00:00")), totals: DailyTotals(napCount: 2))
        let lines = en.whatIfLines(preview, daySleep: sleep)
        #expect(lines.map(\.id) == ["sleepPlanWhatIfWake", "sleepPlanWhatIfNap", "sleepPlanWhatIfBedtime"])
        #expect(lines[0].title == "Wakes" && lines[0].value == "10:15" && lines[0].detail == "1h 15m nap")
        #expect(lines[1].title == "Nap 3" && lines[1].value == "12:30–13:00" && lines[1].detail == "About 1h 10m")
        #expect(lines[2].value == "19:15–19:45" && lines[2].detail == "unchanged")
        let later = SleepWhatIf(wakes: at("10:15"), napMinutes: 75, nextNap: nil, bedtime: bed, bedtimeShiftMinutes: 20)
        #expect(en.whatIfLines(later, daySleep: sleep)[1].title == "No more naps today")
        #expect(en.whatIfLines(later, daySleep: sleep)[2].detail == "20 min later")
        let earlier = SleepWhatIf(
            wakes: at("10:15"), napMinutes: 75, nextNap: nil, bedtime: bed, bedtimeShiftMinutes: -15)
        #expect(sv.whatIfLines(earlier, daySleep: sleep)[2].detail == "15 min tidigare")
        #expect(sv.whatIfLines(earlier, daySleep: sleep)[0].title == "Vaknar")
    }

    @Test("controls copy: the adjusted note and the bedtime value")
    func controls() {
        #expect(
            en.napCountAdjustedNote(wanted: 1, shown: 3)
                == "1 nap doesn't fit today's wake windows, so the plan shows 3.")
        #expect(
            en.napCountAdjustedNote(wanted: 4, shown: 3)
                == "4 naps don't fit today's wake windows, so the plan shows 3.")
        #expect(
            sv.napCountAdjustedNote(wanted: 4, shown: 3)
                == "4 tupplurar ryms inte i dagens vakenfönster, så planen visar 3.")
        var adjusted = SleepPrediction(
            state: .awake, confidence: .high, sampleDays: 21, adjustmentReasons: [], remainingNaps: [],
            generatedAt: at("15:00"))
        adjusted.plannedNapsToday = 3
        adjusted.napCountAdjusted = true
        #expect(
            en.napCountAdjustedNote(adjusted, wanted: 4)
                == "4 naps don't fit today's wake windows, so the plan shows 3.")
        #expect(en.napCountAdjustedNote(adjusted, wanted: nil) == nil)
        // SWF-85 Q4: the "No sleep logged" notice already says the plan is off.
        adjusted.noSleepSince = at("10:15")
        #expect(en.napCountAdjustedNote(adjusted, wanted: 4) == nil)
        adjusted.noSleepSince = nil
        adjusted.napCountAdjusted = false
        #expect(en.napCountAdjustedNote(adjusted, wanted: 4) == nil)
        #expect(en.bedtimeTargetValue(nil, auto: at("19:45")) == "Auto, 19:45")
        #expect(en.bedtimeTargetValue(nil, auto: nil) == "Auto")
        #expect(en.bedtimeTargetValue(19 * 60 + 15, auto: at("19:45")) == "19:15")
    }
}
