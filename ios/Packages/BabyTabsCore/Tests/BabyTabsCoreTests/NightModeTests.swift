import Foundation
import Testing

@testable import BabyTabsCore

@Suite struct NightModeTests {
    private typealias F = SleepFixture
    private let day = "2026-11-20"
    private let schedule = NightModeSettings(scheduled: true)

    @Test func offByDefault() {
        #expect(!NightModeSettings().isActive(at: F.at(day, "03:00")))
    }

    @Test func manualIsOnAllDay() {
        #expect(NightModeSettings(manual: true).isActive(at: F.at(day, "12:00")))
    }

    @Test(arguments: [
        ("21:59", false), ("22:00", true), ("23:30", true), ("00:00", true), ("03:00", true), ("05:59", true),
        ("06:00", false), ("12:00", false),
    ])
    func aWindowAcrossMidnight(time: String, active: Bool) {
        #expect(schedule.isActive(at: F.at(day, time)) == active)
    }

    @Test func aDaytimeWindow() {
        let nap = NightModeSettings(scheduled: true, fromMinute: 13 * 60, toMinute: 15 * 60)
        #expect(nap.isActive(at: F.at(day, "14:00")))
        #expect(!nap.isActive(at: F.at(day, "15:00")))
        #expect(!nap.isActive(at: F.at(day, "12:59")))
    }

    @Test func fromEqualToIsOff() {
        let empty = NightModeSettings(scheduled: true, fromMinute: 22 * 60, toMinute: 22 * 60)
        #expect(!empty.isActive(at: F.at(day, "22:00")))
        #expect(!empty.isActive(at: F.at(day, "03:00")))
    }

    /// The Stockholm wall clock, on the night the clocks go back.
    @Test func dstNightUsesTheWallClock() {
        #expect(schedule.isActive(at: F.at("2026-10-25", "05:30")))
        #expect(!schedule.isActive(at: F.at("2026-10-25", "06:30")))
    }
}
