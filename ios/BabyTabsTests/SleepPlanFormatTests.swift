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

    @Test("nap length is the P25–P75 range")
    func length() {
        #expect(en.napLength(nap) == "45 min–1h 25m")
        #expect(sv.napLength(nap) == "45 min–1 h 25 min")
        let steady = PredictedNap(
            windowStart: at("12:30"), pointEstimate: at("12:45"), windowEnd: at("13:00"),
            durationMinMinutes: 75, durationMedianMinutes: 75, durationMaxMinutes: 75)
        #expect(en.napLength(steady) == "1h 15m")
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
}

// The Sleep plan sheet's lines (SWF-62: moved down from SleepPredictionUITests).
@Suite struct SleepPlanLinesTests {
    private let later = PredictedNap(
        windowStart: at("15:30"), pointEstimate: at("15:45"), windowEnd: at("16:00"),
        durationMinMinutes: 30, durationMedianMinutes: 35, durationMaxMinutes: 40)
    private let bedtime = PredictedTimeWindow(
        windowStart: at("19:00"), pointEstimate: at("19:15"), windowEnd: at("19:30"))
    private let wake = PredictedTimeWindow(windowStart: at("06:15"), pointEstimate: at("06:30"), windowEnd: at("06:45"))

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

    @Test("awake: the next nap, a later nap, then bedtime")
    func restOfTheDay() {
        let p = prediction(.awake, next: nap, remaining: [later], bedtime: bedtime)
        #expect(
            en.sleepPlanLines(p) == [
                SleepPlanLine(
                    id: "sleepPlanNap-0", title: "Next nap", value: "12:30–13:00", detail: "Length 45 min–1h 25m",
                    symbol: "moon.zzz"),
                SleepPlanLine(
                    id: "sleepPlanNap-1", title: "Later nap", value: "15:30–16:00", detail: "Length 30 min–40 min",
                    symbol: "moon.zzz"),
                SleepPlanLine(id: "sleepPlanBedtime", title: "Bedtime", value: "19:00–19:30", symbol: "bed.double"),
            ])
        #expect(sv.sleepPlanLines(p).map(\.title) == ["Nästa tupplur", "Senare tupplur", "Läggdags"])
    }

    @Test("no sleep logged for hours: the notice alone, no naps, no bedtime and no \"No more naps\"")
    func noticeWithoutNaps() {
        let p = prediction(.awake, noSleepSince: at("10:15"))
        #expect(
            en.sleepPlanLines(p) == [
                SleepPlanLine(id: "sleepPlanNoSleepSince", title: "No sleep logged since 10:15", symbol: "moon.zzz")
            ])
        #expect(sv.sleepPlanLines(p).map(\.title) == ["Ingen sömn loggad sedan 10:15"])
    }

    @Test("a night waking leads with the morning wake and says nothing about naps")
    func nightWaking() {
        let p = prediction(.awake, wake: wake)
        #expect(
            en.sleepPlanLines(p) == [
                SleepPlanLine(id: "sleepPlanWake", title: "Morning wake", value: "06:15–06:45", symbol: "sun.horizon")
            ])
    }

    @Test("asleep: the expected wake, then the naps after this one are later naps")
    func asleep() {
        let p = prediction(.asleep, remaining: [later], wake: wake, bedtime: bedtime)
        #expect(en.sleepPlanLines(p).map(\.title) == ["Expected wake", "Later nap", "Bedtime"])
        #expect(en.sleepPlanLines(p).map(\.id) == ["sleepPlanWake", "sleepPlanNap-0", "sleepPlanBedtime"])
    }

    @Test("awake with nothing left: no more naps today")
    func nothingLeft() {
        #expect(
            en.sleepPlanLines(prediction(.awake)) == [
                SleepPlanLine(id: "sleepPlanNoNaps", title: "No more naps today", symbol: "moon.zzz")
            ])
        #expect(
            en.sleepPlanLines(prediction(.awake, bedtime: bedtime)).map(\.id) == [
                "sleepPlanNoNaps", "sleepPlanBedtime",
            ])
    }

    @Test("a late short nap gives the bedtime-guardrail reason")
    func bedtimeGuardrailReason() {
        #expect(en.sleepReason([.bedtimeGuardrail, .shortPreviousNap]) == "Earlier bedtime instead of a late nap")
    }
}

/// SWF-72: the visual day, Compare, What-if and controls copy.
@Suite struct SleepPlanDayFormatTests {
    @Test("the day strip reads as one sentence for VoiceOver")
    func dayStripLabel() {
        let awake = SleepPrediction(
            state: .awake, confidence: .high, sampleDays: 14, adjustmentReasons: [], nextNap: nap, remainingNaps: [],
            projectedBedtime: PredictedTimeWindow(
                windowStart: at("19:15"), pointEstimate: at("19:30"), windowEnd: at("19:45")),
            generatedAt: at("10:00"))
        let slept = DaySleep(
            day: BabyDay(date: "2026-11-20", start: at("00:00")), totals: DailyTotals(sleepMinutes: 735, sleepCount: 2))
        var unlogged = slept
        unlogged.day = BabyDay(date: "2026-11-20", start: at("22:00"), hasBedtime: false)
        #expect(
            en.sleepPlanDayLabel(awake, daySleep: slept)
                == "Slept 12h 15m since bedtime. Next nap 12:45. Bedtime 19:30.")
        #expect(
            en.sleepPlanDayLabel(awake, daySleep: unlogged)
                == "Slept 12h 15m since 22:00. Next nap 12:45. Bedtime 19:30.")
        #expect(
            sv.sleepPlanDayLabel(awake, daySleep: slept)
                == "Sovit 12 h 15 min sedan läggdags. Nästa tupplur 12:45. Läggdags 19:30.")
        var asleep = awake
        asleep.state = .asleep
        asleep.nextNap = nil
        asleep.expectedWake = PredictedTimeWindow(
            windowStart: at("12:30"), pointEstimate: at("12:40"), windowEnd: at("13:00"))
        #expect(en.sleepPlanDayLabel(asleep, daySleep: nil) == "Expected wake 12:40. Bedtime 19:30.")
    }

    @Test("Compare titles and one-line summaries")
    func compare() {
        #expect(en.comparePlanTitle(.auto, planned: 3) == "Auto (3)")
        #expect(en.comparePlanTitle(.init(napCount: 2), planned: 2) == "2 naps")
        #expect(en.comparePlanTitle(.init(napCount: 1), planned: 1) == "1 nap")
        #expect(sv.comparePlanTitle(.init(napCount: 2), planned: 2) == "2 tupplurar")
        let awake = SleepPlanSummary(next: at("12:45"), nextIsWake: false, moreNaps: 2, bedtime: at("19:30"))
        #expect(en.comparePlanSummary(awake) == "next nap ~12:45 · 2 more naps · bed 19:30")
        #expect(sv.comparePlanSummary(awake) == "nästa tupplur ~12:45 · 2 tupplurar till · läggdags 19:30")
        let asleep = SleepPlanSummary(next: at("15:00"), nextIsWake: true, moreNaps: 1, bedtime: at("19:45"))
        #expect(en.comparePlanSummary(asleep) == "wake ~15:00 · 1 more nap · bed 19:45")
        let none = SleepPlanSummary(next: at("15:00"), nextIsWake: true, moreNaps: 0, bedtime: at("19:45"))
        #expect(en.comparePlanSummary(none) == "wake ~15:00 · no more naps · bed 19:45")
    }

    @Test("What-if rows: wake and nap length, next nap or none, bedtime shift")
    func whatIf() {
        let bed = PredictedTimeWindow(windowStart: at("19:15"), pointEstimate: at("19:30"), windowEnd: at("19:45"))
        let preview = SleepWhatIf(
            wakes: at("10:15"), napMinutes: 75, nextNap: nap, bedtime: bed, bedtimeShiftMinutes: 0)
        let lines = en.whatIfLines(preview)
        #expect(lines.map(\.id) == ["sleepPlanWhatIfWake", "sleepPlanWhatIfNap", "sleepPlanWhatIfBedtime"])
        #expect(lines[0].title == "Wakes" && lines[0].value == "10:15" && lines[0].detail == "1h 15m nap")
        #expect(lines[1].title == "Next nap" && lines[1].value == "12:30–13:00")
        #expect(lines[2].value == "19:15–19:45" && lines[2].detail == "unchanged")
        let later = SleepWhatIf(wakes: at("10:15"), napMinutes: 75, nextNap: nil, bedtime: bed, bedtimeShiftMinutes: 20)
        #expect(en.whatIfLines(later)[1].title == "No more naps today")
        #expect(en.whatIfLines(later)[2].detail == "20 min later")
        let earlier = SleepWhatIf(
            wakes: at("10:15"), napMinutes: 75, nextNap: nil, bedtime: bed, bedtimeShiftMinutes: -15)
        #expect(sv.whatIfLines(earlier)[2].detail == "15 min tidigare")
        #expect(sv.whatIfLines(earlier)[0].title == "Vaknar")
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
        #expect(en.bedtimeTargetValue(nil, auto: at("19:45")) == "Auto · 19:45")
        #expect(en.bedtimeTargetValue(nil, auto: nil) == "Auto")
        #expect(en.bedtimeTargetValue(19 * 60 + 15, auto: at("19:45")) == "19:15")
    }
}
