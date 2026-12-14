import BabyTabsCore
import Foundation
import Testing

@testable import BabyTabs

/// The Sounds sheet and row copy (SWF-74), in both languages.
@Suite struct SoundsFormatTests {
    private let en = TodayFormat(language: "en")
    private let sv = TodayFormat(language: "sv")

    @Test func soundNamesAndTimers() {
        #expect(NoiseType.allCases.map(en.soundName) == ["White", "Pink", "Brown"])
        #expect(NoiseType.allCases.map(sv.soundName) == ["Vitt", "Rosa", "Brunt"])
        #expect(NoiseTimerOption.allCases.map(en.timerLabel) == ["15 min", "30 min", "60 min", "Off"])
        #expect(NoiseTimerOption.allCases.map(sv.timerLabel) == ["15 min", "30 min", "60 min", "Av"])
    }

    @Test func subtitle() throws {
        let end = try #require(APIDate.parse("2026-11-20T14:12:00Z"))
        #expect(en.soundsSubtitle(playing: true, paused: false, endDate: end) == "Playing · stops at 15:12")
        #expect(sv.soundsSubtitle(playing: true, paused: false, endDate: end) == "Spelar · slutar 15:12")
        #expect(en.soundsSubtitle(playing: true, paused: false, endDate: nil) == "Playing")
        #expect(en.soundsSubtitle(playing: false, paused: true, endDate: nil) == "Paused")
        #expect(sv.soundsSubtitle(playing: false, paused: false, endDate: nil) == "Spelar inte")
    }

    @Test func status() {
        #expect(en.soundStatus(.brown, playing: true, timer: .sixty, remaining: 42 * 60) == "Brown noise · 42 min left")
        #expect(
            en.soundStatus(.brown, playing: true, timer: .sixty, remaining: 41 * 60 + 1) == "Brown noise · 42 min left")
        #expect(en.soundStatus(.pink, playing: true, timer: .sixty, remaining: 60 * 60) == "Pink noise · 1h left")
        #expect(sv.soundStatus(.white, playing: true, timer: .fifteen, remaining: 300) == "Vitt brus · 5 min kvar")
        #expect(en.soundStatus(.white, playing: true, timer: .fifteen, remaining: 60) == "White noise · fading out")
        #expect(sv.soundStatus(.white, playing: true, timer: .fifteen, remaining: 12) == "Vitt brus · tonar ut")
        #expect(
            en.soundStatus(.brown, playing: true, timer: .off, remaining: nil) == "Brown noise · plays until stopped")
        #expect(en.soundStatus(.brown, playing: false, timer: .thirty, remaining: nil) == "Brown noise · 30 min")
        #expect(sv.soundStatus(.pink, playing: false, timer: .off, remaining: nil) == "Rosa brus · Av")
    }
}
