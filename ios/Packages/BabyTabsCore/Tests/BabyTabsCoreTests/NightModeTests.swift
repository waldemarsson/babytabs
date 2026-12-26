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
        let nap = NightModeSettings(scheduled: true, usesCustomSchedule: true, fromMinute: 13 * 60, toMinute: 15 * 60)
        #expect(nap.isActive(at: F.at(day, "14:00")))
        #expect(!nap.isActive(at: F.at(day, "15:00")))
        #expect(!nap.isActive(at: F.at(day, "12:59")))
    }

    @Test func fromEqualToIsOff() {
        let empty = NightModeSettings(
            scheduled: true, usesCustomSchedule: true, fromMinute: 22 * 60, toMinute: 22 * 60)
        #expect(!empty.isActive(at: F.at(day, "22:00")))
        #expect(!empty.isActive(at: F.at(day, "03:00")))
    }

    /// SWF-114: without its own times the schedule is the baby's night window, whatever From/To hold.
    @Test(arguments: [("18:59", false), ("19:00", true), ("07:59", true), ("08:00", false)])
    func followsTheBabysNightWindow(time: String, active: Bool) {
        let window = NightWindow(startMinute: 19 * 60, endMinute: 8 * 60)!
        let follows = NightModeSettings(scheduled: true, fromMinute: 23 * 60, toMinute: 5 * 60)
        #expect(follows.isActive(at: F.at(day, time), window: window) == active)
        #expect(follows.schedule(following: window) == (19 * 60, 8 * 60))
    }

    @Test func customTimesIgnoreTheBabysWindow() {
        let window = NightWindow(startMinute: 19 * 60, endMinute: 8 * 60)!
        let custom = NightModeSettings(scheduled: true, usesCustomSchedule: true, fromMinute: 23 * 60, toMinute: 5 * 60)
        #expect(!custom.isActive(at: F.at(day, "20:00"), window: window))
        #expect(custom.isActive(at: F.at(day, "23:30"), window: window))
    }

    /// Old phones saved 22:00–06:00 on any toggle: only other times were chosen by hand.
    @Test(
        arguments: [
            (nil, nil, false), (22 * 60, 6 * 60, false), (21 * 60, 6 * 60, true), (22 * 60, 7 * 60, true),
            (22 * 60, nil, false),
        ] as [(Int?, Int?, Bool)])
    func migratesOnlyChosenTimesAsCustom(from: Int?, to: Int?, custom: Bool) {
        #expect(NightModeSettings.savedTimesAreCustom(fromMinute: from, toMinute: to) == custom)
    }

    /// The Stockholm wall clock, on the night the clocks go back.
    @Test func dstNightUsesTheWallClock() {
        #expect(schedule.isActive(at: F.at("2026-10-25", "05:30")))
        #expect(!schedule.isActive(at: F.at("2026-10-25", "06:30")))
    }

    /// SWF-183 AC8: the two old switches read as one choice, and nobody's screen changes.
    @Test(
        arguments: [
            (true, false, .always), (true, true, .always), (false, true, .atNight), (false, false, .off),
        ] as [(Bool, Bool, NightModeSettings.Mode)])
    func oldSwitchesReadAsOneChoice(manual: Bool, scheduled: Bool, mode: NightModeSettings.Mode) {
        let old = NightModeSettings(
            manual: manual, scheduled: scheduled, usesCustomSchedule: true, fromMinute: 21 * 60, toMinute: 5 * 60)
        #expect(old.mode == mode)
        #expect(old.isActive(at: F.at(day, "12:00")) == (mode == .always))
        #expect(old.isActive(at: F.at(day, "21:30")) == (mode != .off))
    }

    /// And back: each choice saves switches an older version shows the same way, own hours untouched.
    @Test(
        arguments: [(.off, false, false), (.always, true, false), (.atNight, false, true)]
            as [(NightModeSettings.Mode, Bool, Bool)])
    func aChoiceSavesTheOldSwitches(mode: NightModeSettings.Mode, manual: Bool, scheduled: Bool) {
        var settings = NightModeSettings(
            manual: true, scheduled: true, usesCustomSchedule: true, fromMinute: 21 * 60, toMinute: 5 * 60)
        settings.mode = mode
        #expect(
            settings
                == NightModeSettings(
                    manual: manual, scheduled: scheduled, usesCustomSchedule: true, fromMinute: 21 * 60,
                    toMinute: 5 * 60))
        #expect(settings.mode == mode)
    }
}
