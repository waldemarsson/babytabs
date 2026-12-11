import SwiftUI

// Sleep Refresh (SWF-76): the target state of SWF-68–75, drawn on the shipping app's look
// (`ios/BabyTabs/Theme/Theme.swift`, `Screens/TodayComponents.swift`) rather than the older
// direction D. Copied, not referenced, so the two projects stay apart.

/// The shipping app's tokens, plus the Ultra-Dim night palette (spec D4).
enum SR {
    static let bg = Color(hex: 0x15171a)
    static let surface = Color(hex: 0x1e2124)
    static let surfaceAlt = Color(hex: 0x262a2e)
    static let divider = Color.white.opacity(0.08)
    static let textPrimary = Color(hex: 0xf3f2ef)
    static let textSecondary = Color(hex: 0x9ba0a6)
    static let textTertiary = Color(hex: 0x787d82)
    static let textDisabled = Color(hex: 0x565b60)
    static let sage = Color(hex: 0x8fb8a8)

    static let sleep = Color(hex: 0x8f94f0)
    /// Night sleep, a deeper shade of the sleep color, so night and naps read apart.
    static let night = Color(hex: 0x5c61c4)
    static let breastfeed = Color(hex: 0xf29e61)
    static let bottle = Color(hex: 0xebc46b)
    static let diaper = Color(hex: 0x61c4c2)
    static let vitaminD = Color(hex: 0xe885a8)

    static let amber = Color(hex: 0xe0a060)
    static let amberDim = Color(hex: 0xe0a060, opacity: 0.6)
    static let amberFaint = Color(hex: 0xe0a060, opacity: 0.35)
    static let nightFill = Color(hex: 0x0f0d0a)
}

extension Color {
    fileprivate init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB, red: Double(hex >> 16 & 0xff) / 255, green: Double(hex >> 8 & 0xff) / 255,
            blue: Double(hex & 0xff) / 255, opacity: opacity)
    }
}

/// English, or the draft Swedish for the three dense screens (`-lang sv`, spec D2).
enum Lang {
    static let sv = UserDefaults.standard.string(forKey: "lang") == "sv"
}

func tr(_ en: String, _ sv: String) -> String { Lang.sv ? sv : en }

/// "06:10" from minutes since midnight.
func hm(_ minutes: Int) -> String {
    let m = ((minutes % 1440) + 1440) % 1440
    return String(format: "%02d:%02d", m / 60, m % 60)
}

/// The shipping app's durations: "6h 10m", "45 min" (sv "6 h 10 min").
func dur(_ minutes: Int) -> String {
    let h = minutes / 60
    let m = minutes % 60
    if h == 0 { return "\(m) min" }
    if m == 0 { return tr("\(h)h", "\(h) h") }
    return tr("\(h)h \(String(format: "%02d", m))m", "\(h) h \(String(format: "%02d", m)) min")
}

/// A sleep on one calendar day, in minutes since that day's midnight (a sleep crossing midnight is
/// two blocks, one per day).
struct SleepBlock: Identifiable, Hashable {
    var id: String { "\(start)-\(end)-\(predicted)" }
    let start: Int
    let end: Int
    var night = false
    var predicted = false
    var minutes: Int { end - start }
}

/// The one synthetic day every Sleep Refresh screen shows (AC5): Saturday Dec 6, 14:30, Elsa,
/// 9 weeks. Night Fri 22:00–06:10, naps 08:15–08:45 and 12:10–12:40, awake since 12:40.
enum SRDay {
    static let now = 14 * 60 + 30
    static let nightNow = 3 * 60

    static let nightStart = 22 * 60
    static let nightEnd = 6 * 60 + 10
    static let logged: [SleepBlock] = [
        SleepBlock(start: 0, end: nightEnd, night: true),
        SleepBlock(start: 8 * 60 + 15, end: 8 * 60 + 45),
        SleepBlock(start: 12 * 60 + 10, end: 12 * 60 + 40),
    ]
    static let awakeSince = 12 * 60 + 40
    static var nightMinutes: Int { logged.filter(\.night).reduce(0) { $0 + $1.minutes } }
    static var napMinutes: Int { logged.filter { !$0.night }.reduce(0) { $0 + $1.minutes } }
    static var napCount: Int { logged.filter { !$0.night }.count }

    /// Auto: 4 naps at 9 weeks, two left today, then bedtime.
    static let nextNapWindow = (start: 14 * 60 + 45, end: 15 * 60 + 15)
    static let predictedAuto: [SleepBlock] = [
        SleepBlock(start: 14 * 60 + 45, end: 15 * 60 + 25, predicted: true),
        SleepBlock(start: 17 * 60 + 10, end: 17 * 60 + 40, predicted: true),
        SleepBlock(start: 19 * 60 + 45, end: 1440, night: true, predicted: true),
    ]
    static let bedtimeWindow = (start: 19 * 60 + 30, end: 20 * 60)
    /// The `3 naps` override: one longer nap, earlier bedtime.
    static let predictedThree: [SleepBlock] = [
        SleepBlock(start: 15 * 60, end: 15 * 60 + 50, predicted: true),
        SleepBlock(start: 19 * 60 + 15, end: 1440, night: true, predicted: true),
    ]
    /// Typical wake window at this age, for the prediction line's progress accent.
    static let wakeWindow = 125

    /// The asleep state (captures 3, 9, 14): a third nap running since 14:12.
    static let runningNapStart = 14 * 60 + 12
    static let expectedWake = (start: 14 * 60 + 55, end: 15 * 60 + 10)
}

/// 30 days of synthetic sleep up to today, generated from a fixed seed so every run draws the same
/// chart. Nov 29 has no logs (an empty raster row, not a dropped one).
enum SRHistory {
    struct Night {
        let day: Int  // index of the evening's day
        let bedtime: Int  // minutes since that evening's midnight
        let wake: Int  // minutes since the next midnight
        let wakings: [(start: Int, end: Int)]  // minutes since the next midnight
        var longestStretch: Int {
            var marks = [bedtime - 1440] + wakings.flatMap { [$0.start, $0.end] } + [wake]
            var longest = 0
            while marks.count >= 2 {
                longest = max(longest, marks[1] - marks[0])
                marks.removeFirst(2)
            }
            return longest
        }
    }

    static let count = 30
    static let emptyDay = 22  // Nov 29
    static let today = count - 1  // Dec 6

    static func label(_ index: Int) -> String {
        let calendar = Calendar(identifier: .gregorian)
        let today = DateComponents(calendar: calendar, year: 2025, month: 12, day: 6).date!
        let date = calendar.date(byAdding: .day, value: index - Self.today, to: today)!
        return date.formatted(
            Date.FormatStyle(locale: Locale(identifier: Lang.sv ? "sv_SE" : "en_US")).month(.abbreviated).day())
    }

    private static func noise(_ i: Int, _ salt: Int) -> Double {
        let x = sin(Double(i) * 12.9898 + Double(salt) * 78.233) * 43758.5453
        return x - x.rounded(.down)
    }

    /// Nights by the evening they start on; the night from Dec 5 into today is the sample's.
    static let nights: [Night] = (0..<(count - 1)).compactMap { i in
        if i == emptyDay || i == emptyDay - 1 { return nil }
        if i == today - 1 { return Night(day: i, bedtime: SRDay.nightStart, wake: SRDay.nightEnd, wakings: []) }
        let bed = 21 * 60 + 35 + Int(noise(i, 1) * 45)
        let wake = 5 * 60 + 50 + Int(noise(i, 2) * 50)
        var wakings = [(start: 60 + Int(noise(i, 3) * 70), end: 0)]
        wakings[0].end = wakings[0].start + 15 + Int(noise(i, 4) * 15)
        if noise(i, 5) > 0.45 {
            let start = 3 * 60 + 10 + Int(noise(i, 6) * 60)
            wakings.append((start, start + 12 + Int(noise(i, 7) * 15)))
        }
        return Night(day: i, bedtime: bed, wake: wake, wakings: wakings)
    }

    /// Each day's blocks, midnight-split; today is the sample day so far.
    static let days: [[SleepBlock]] = (0..<count).map { i in
        if i == emptyDay { return [] }
        if i == today { return SRDay.logged }
        var blocks: [SleepBlock] = []
        if let morning = nights.first(where: { $0.day == i - 1 }) {
            var start = 0
            for waking in morning.wakings {
                blocks.append(SleepBlock(start: start, end: waking.start, night: true))
                start = waking.end
            }
            blocks.append(SleepBlock(start: start, end: morning.wake, night: true))
        }
        let napStarts = [8 * 60 + 20, 11 * 60 + 30, 14 * 60 + 40, 17 * 60 + 20]
        for (n, base) in napStarts.enumerated() {
            let start = base + Int(noise(i, 10 + n) * 40) - 20
            let length = n == 3 ? 25 + Int(noise(i, 20 + n) * 15) : 30 + Int(noise(i, 20 + n) * 50)
            blocks.append(SleepBlock(start: start, end: start + length))
        }
        if let evening = nights.first(where: { $0.day == i }) {
            blocks.append(SleepBlock(start: evening.bedtime, end: 1440, night: true))
        }
        return blocks
    }

    static func night(_ i: Int) -> Int { days[i].filter(\.night).reduce(0) { $0 + $1.minutes } }
    static func naps(_ i: Int) -> Int { days[i].filter { !$0.night }.reduce(0) { $0 + $1.minutes } }

    /// The 7-day rolling average of full logged days ending on `i` (today partial and empty days
    /// skipped).
    static func rollingAverage(_ i: Int) -> Double? {
        let window = (max(0, i - 6)...i).filter { $0 != emptyDay && $0 != today }
        guard !window.isEmpty else { return nil }
        return Double(window.reduce(0) { $0 + night($1) + naps($1) }) / Double(window.count)
    }

    // The KPI strip, over the 14 days before today.
    static let kpiDays = ((today - 14)..<today).filter { $0 != emptyDay }
    static let kpiNights = nights.filter { $0.day >= today - 15 && $0.day < today - 1 }
    static var averageTotal: Int { kpiDays.reduce(0) { $0 + night($1) + naps($1) } / kpiDays.count }
    static var averageNight: Int { kpiDays.reduce(0) { $0 + night($1) } / kpiDays.count }
    static var averageNaps: Int { kpiDays.reduce(0) { $0 + naps($1) } / kpiDays.count }
    static var wakingsPerNight: Double {
        Double(kpiNights.reduce(0) { $0 + $1.wakings.count }) / Double(kpiNights.count)
    }
    static var longestStretch: Int { kpiNights.map(\.longestStretch).reduce(0, +) / kpiNights.count }
    static var medianBedtime: Int { median(kpiNights.map(\.bedtime)) }
    static var medianWake: Int { median(kpiNights.map(\.wake)) }
    private static func median(_ values: [Int]) -> Int { values.sorted()[values.count / 2] }

    /// Age-typical total sleep at 2–3 months, in hours (US National Sleep Foundation range).
    static let typical = 14.0...17.0
}
