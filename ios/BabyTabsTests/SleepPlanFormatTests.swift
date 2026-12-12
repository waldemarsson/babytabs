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
            ("12:00", "In 30 min", "Om 30 min"),
            ("12:40", "Window open", "Fönstret är öppet"),
            ("13:20", "Past typical window", "Efter det vanliga fönstret"),
        ])
    func status(now: String, english: String, swedish: String) {
        #expect(en.napWindowStatus(nap, now: at(now)) == english)
        #expect(sv.napWindowStatus(nap, now: at(now)) == swedish)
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
