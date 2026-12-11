import BabyTabsCore
import Foundation

/// Stockholm-local sleep logs for the app-hosted prediction tests. `BabyTabsCoreTests` has the
/// engine-based fixture; this one stays on the public API so the engine's internals stay internal.
nonisolated enum SleepFixture {
    private static let stockholm: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        return calendar
    }()

    /// `day` (`YYYY-MM-DD`) at Stockholm clock `hhmm`; `"25:30"` is 01:30 the next day.
    static func at(_ day: String, _ hhmm: String) -> Date {
        let parts = hhmm.split(separator: ":").compactMap { Int($0) }
        let onDay = parts[0] >= 24 ? try! AppTimeZone.addDays(1, to: day) : day
        let (start, _) = try! AppTimeZone.dayRange(onDay)
        return stockholm.date(bySettingHour: parts[0] % 24, minute: parts[1], second: 0, of: start)!
    }

    static func sleep(_ day: String, _ from: String, _ to: String?) -> SleepInterval {
        SleepInterval(start: at(day, from), end: to.map { at(day, $0) })
    }

    static let typicalNaps = [("09:00", "10:15"), ("12:45", "14:00"), ("16:30", "17:00")]

    /// `count` regular days before `today`: night 19:30 → 06:30 and the given naps.
    /// The night into `today` is included (ending 06:30 on `today`).
    static func regularDays(
        before today: String, count: Int, naps: [(String, String)] = typicalNaps,
        bedtime: String = "19:30", wake: String = "06:30"
    ) -> [SleepInterval] {
        var out: [SleepInterval] = []
        for offset in stride(from: count, through: 1, by: -1) {
            let day = try! AppTimeZone.addDays(-offset, to: today)
            let next = try! AppTimeZone.addDays(1, to: day)
            out += naps.map { sleep(day, $0.0, $0.1) }
            out.append(SleepInterval(start: at(day, bedtime), end: at(next, wake)))
        }
        return out
    }
}
