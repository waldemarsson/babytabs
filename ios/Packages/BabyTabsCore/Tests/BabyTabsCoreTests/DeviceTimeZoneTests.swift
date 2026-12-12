import Foundation
import Testing

@testable import BabyTabsCore

/// SWF-71 AC7: with "Follow device timezone" on, days, clock times, the night rule, the engine and
/// reminders use the device's zone. Each test passes the zone explicitly; the shared default stays
/// Stockholm, so parallel tests never see it change.
private let newYork = TimeZone(identifier: "America/New_York")!
private let tokyo = TimeZone(identifier: "Asia/Tokyo")!
private let kolkata = TimeZone(identifier: "Asia/Kolkata")!
private typealias F = SleepFixture

private func instant(_ iso: String) -> Date { try! Date(iso, strategy: .iso8601) }

@Suite struct DeviceTimeZoneTests {
    @Test func resolvesToStockholmUnlessFollowingTheDevice() {
        #expect(AppTimeZone.resolve(followsDevice: false, device: tokyo) == AppTimeZone.defaultZone)
        #expect(AppTimeZone.resolve(followsDevice: true, device: tokyo) == tokyo)
        #expect(AppTimeZone.followsDevice == false)
        #expect(AppTimeZone.current == AppTimeZone.defaultZone)
    }

    @Test func dayBoundariesFollowTheZone() throws {
        // 2026-07-15 23:30 UTC: still the 15th in New York, already the 16th in Tokyo and Stockholm.
        let at = instant("2026-07-15T23:30:00Z")
        #expect(AppTimeZone.appDateString(at: at, in: newYork) == "2026-07-15")
        #expect(AppTimeZone.appDateString(at: at, in: tokyo) == "2026-07-16")
        #expect(AppTimeZone.appHour(at: at, in: newYork) == 19)
        #expect(AppTimeZone.appHour(at: at, in: kolkata) == 5)
        let range = try AppTimeZone.dayRange("2026-07-16", in: tokyo)
        #expect(range.start == instant("2026-07-15T15:00:00Z"))
        #expect(AppTimeZone.timelineDates(now: at, in: newYork) == ("2026-07-15", "2026-07-14"))
    }

    @Test func newYorkDSTDaysAre23And25Hours() throws {
        let spring = try AppTimeZone.dayRange("2026-03-08", in: newYork)
        #expect(spring.end.timeIntervalSince(spring.start) == 23 * 3600)
        let fall = try AppTimeZone.dayRange("2026-11-01", in: newYork)
        #expect(fall.end.timeIntervalSince(fall.start) == 25 * 3600)
        let split = AppTimeZone.splitByDay(
            start: instant("2026-03-08T03:00:00Z"), end: instant("2026-03-08T10:00:00Z"), in: newYork)
        #expect(split.map(\.date) == ["2026-03-07", "2026-03-08"])
        #expect(split.map(\.duration) == [2 * 3600, 5 * 3600])
    }

    @Test func clockAndMinuteOfDayHandleHalfHourAndDSTZones() {
        let h = SleepPredictionEngine.hours
        // 2026-07-15 00:00 UTC is 05:30 in Kolkata.
        #expect(SleepPredictionEngine.minuteOfDay(h(instant("2026-07-15T00:00:00Z")), in: kolkata) == 330)
        let tenPm = SleepPredictionEngine.clock(22 * 60, dayOf: h(instant("2026-07-15T06:00:00Z")), in: kolkata)
        #expect(SleepPredictionEngine.date(tenPm) == instant("2026-07-15T16:30:00Z"))
        // New York's spring-forward day: 22:00 is EDT (−4).
        let ny = SleepPredictionEngine.clock(22 * 60, dayOf: h(instant("2026-03-08T12:00:00Z")), in: newYork)
        #expect(SleepPredictionEngine.date(ny) == instant("2026-03-09T02:00:00Z"))
    }

    @Test func theNightWindowIsTheZonesNight() {
        let start = F.at("2026-11-20", "21:30", in: newYork)
        let end = F.at("2026-11-21", "06:00", in: newYork)
        #expect(NightSleepRule.isNight(start: start, end: end, zone: newYork))
        // A New York 14:00–16:30 nap is 20:00–22:30 in Stockholm: night there.
        let nap = (F.at("2026-11-20", "14:00", in: newYork), F.at("2026-11-20", "16:30", in: newYork))
        #expect(!NightSleepRule.isNight(start: nap.0, end: nap.1, zone: newYork))
        #expect(NightSleepRule.isNight(start: nap.0, end: nap.1, zone: AppTimeZone.defaultZone))
    }

    @Test("the engine plans on the device's clock", arguments: [tokyo, newYork])
    func enginePlansInTheZone(zone: TimeZone) throws {
        let today = "2026-11-20"
        let sleeps = F.regularDays(before: today, count: 30, in: zone)
        let p = SleepPredictionEngine.predict(
            birthDate: "2026-06-01", dueDate: nil, sleeps: sleeps, now: F.at(today, "07:00", in: zone), zone: zone)
        #expect(p.state == .awake)
        let nap = try #require(p.nextNap)
        #expect(abs(nap.pointEstimate.timeIntervalSince(F.at(today, "09:00", in: zone))) <= 15 * 60)
        let bed = try #require(p.projectedBedtime)
        #expect(abs(bed.pointEstimate.timeIntervalSince(F.at(today, "19:30", in: zone))) <= 15 * 60)
        // A waking at 02:00 local is a night waking in that zone.
        let next = try AppTimeZone.addDays(1, to: today)
        let night =
            sleeps + F.typicalNaps.map { F.sleep(today, $0.0, $0.1, in: zone) } + [
                SleepInterval(start: F.at(today, "19:30", in: zone), end: F.at(next, "02:00", in: zone))
            ]
        let waking = SleepPredictionEngine.predict(
            birthDate: "2026-06-01", dueDate: nil, sleeps: night, now: F.at(next, "02:20", in: zone), zone: zone)
        #expect(waking.adjustmentReasons.first == .nightWaking)
    }

    @Test func sleepChartsSplitDaysInTheZone() {
        let sleep = F.sleep("2026-12-04", "22:00", "30:00", in: tokyo)
        let stats = SleepPatternStats(
            sleeps: [sleep], endDate: "2026-12-05", days: 7, now: F.at("2026-12-05", "18:00", in: tokyo), ageDays: 70,
            zone: tokyo)
        #expect(stats.days.first { $0.date == "2026-12-04" }?.nightMinutes == 120)
        #expect(stats.days.first { $0.date == "2026-12-05" }?.nightMinutes == 360)
    }

    @Test func vitaminDRemindersFireAtTheZonesWallTime() {
        let now = F.at("2026-12-11", "08:00", in: newYork)
        let baby = ReminderBaby(
            id: UUID(), name: "Elsa", sleeps: [], prediction: nil, vitaminDLoggedToday: false)
        let plan = ReminderPlanner.plan(
            settings: ReminderSettings(vitaminD: true), preferences: .default, showsNapPrediction: true,
            babies: [baby], ledger: [:], now: now, zone: newYork)
        #expect(plan.requests.first?.fireDate == F.at("2026-12-11", "09:00", in: newYork))
        #expect(plan.requests.first?.id.hasSuffix("2026-12-11") == true)
    }
}

@Suite struct TimeZoneDisplayNameTests {
    @Test(arguments: [
        ("America/New_York", "New York"), ("Asia/Tokyo", "Tokyo"), ("Europe/Stockholm", "Stockholm"),
        ("America/Argentina/Buenos_Aires", "Buenos Aires"),
    ])
    func namesThePlace(id: String, name: String) {
        #expect(AppTimeZone.displayName(TimeZone(identifier: id)!) == name)
    }

    @Test func fallsBackToTheAbbreviation() {
        #expect(AppTimeZone.displayName(TimeZone(identifier: "GMT")!) == "GMT")
    }
}
