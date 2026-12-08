import Foundation
import Testing
@testable import BabyTabs

private let en = TodayFormat(language: "en")
private let sv = TodayFormat(language: "sv")
private func at(_ hhmm: String) -> Date { SleepFixture.at("2026-11-20", hhmm) }

private let nap = PredictedNap(windowStart: at("12:30"), pointEstimate: at("12:45"), windowEnd: at("13:00"),
                               durationMinMinutes: 45, durationMedianMinutes: 70, durationMaxMinutes: 85)

@Suite struct SleepPlanFormatTests {
    @Test("a window is two Stockholm clock times")
    func window() {
        #expect(en.timeWindow(nap.windowStart, nap.windowEnd) == "12:30–13:00")
        #expect(en.timeWindow(at("10:15"), at("10:15")) == "10:15")
    }

    @Test("nap length is the P25–P75 range")
    func length() {
        #expect(en.napLength(nap) == "45 min–1h 25m")
        #expect(sv.napLength(nap) == "45 min–1 h 25 min")
        let steady = PredictedNap(windowStart: at("12:30"), pointEstimate: at("12:45"), windowEnd: at("13:00"),
                                  durationMinMinutes: 75, durationMedianMinutes: 75, durationMaxMinutes: 75)
        #expect(en.napLength(steady) == "1h 15m")
    }

    @Test("the window status is calm: before, open, then past", arguments: [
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
