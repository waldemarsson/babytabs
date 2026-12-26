import Foundation

/// One logged weight (`WeightResponse`): a calendar date and no time.
public struct Weight: Decodable, Equatable, Sendable, Identifiable {
    public let id: String
    /// `yyyy-MM-dd`.
    public let measuredOn: String
    public let grams: Int
    public var notes: String?
    public var loggedByName: String?

    public init(id: String, measuredOn: String, grams: Int, notes: String? = nil, loggedByName: String? = nil) {
        self.id = id
        self.measuredOn = measuredOn
        self.grams = grams
        self.notes = notes
        self.loggedByName = loggedByName
    }
}

/// One Stockholm day's total from `/feeds/breast/history` or `/sleep/history`.
public struct DailyDuration: Decodable, Equatable, Sendable {
    /// `yyyy-MM-dd`.
    public let date: String
    public let totalMinutes: Int

    public init(date: String, totalMinutes: Int) {
        self.date = date
        self.totalMinutes = totalMinutes
    }
}

/// The ranges Trends' Sleep and Breastfeeding pages offer.
public enum HistoryDays: Int, CaseIterable, Sendable {
    case seven = 7
    case fourteen = 14
    case thirty = 30
    case ninety = 90
}

/// A daily average against the same number of days before it, to 5 minutes. Neutral: no direction is
/// better than the other.
public enum PeriodChange: Equatable, Sendable {
    case more(minutes: Int)
    case less(minutes: Int)
    case same

    /// `nil` unless each period has a value on at least half of its `days`.
    init?(minutes: [Int], before: [Int], days: Int) {
        let enough = (days + 1) / 2
        guard minutes.count >= enough, before.count >= enough else { return nil }
        let difference = minutes.mean - before.mean
        let rounded = abs(difference).rounded(toMultipleOf: 5)
        self = abs(difference) <= 5 ? .same : difference > 0 ? .more(minutes: rounded) : .less(minutes: rounded)
    }
}

extension [Int] {
    /// Rounded; 0 when empty.
    var mean: Int { isEmpty ? 0 : Int((Double(reduce(0, +)) / Double(count)).rounded()) }

    /// 0 when empty.
    var median: Int {
        guard !isEmpty else { return 0 }
        let sorted = sorted()
        let mid = count / 2
        return count % 2 == 1 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2
    }
}

extension Int {
    func rounded(toMultipleOf step: Int) -> Int { Int((Double(self) / Double(step)).rounded()) * step }
}

/// Chart axis dates (PWA `formatAxisDate`/`formatShortDate`): a `yyyy-MM-dd` string read and
/// formatted at UTC in the app language, so no device zone can shift the day.
public enum ChartDate {
    public static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    public static func date(_ value: String) -> Date? {
        AppTimeZone.utcMidnight(value)
    }

    /// "Jul 1" (`en`), "1 juli" (`sv`).
    public static func short(_ value: String, language: String) -> String {
        guard let date = date(value) else { return value }
        return date.formatted(
            Date.FormatStyle(locale: locale(language), calendar: utc, timeZone: utc.timeZone).month(.abbreviated).day())
    }

    /// "Jul 1, 2026" / "1 juli 2026" (PWA `formatBirthDate`).
    public static func long(_ value: String, language: String) -> String {
        guard let date = date(value) else { return value }
        return date.formatted(
            Date.FormatStyle(locale: locale(language), calendar: utc, timeZone: utc.timeZone).month(.abbreviated).day()
                .year())
    }

    /// `short`, with the year when `value` isn't in the year of `today`.
    public static func short(_ value: String, today: String, language: String) -> String {
        value.prefix(4) == today.prefix(4) ? short(value, language: language) : long(value, language: language)
    }

    private static func locale(_ language: String) -> Locale {
        Locale(identifier: language == "sv" ? "sv-SE" : "en-US")
    }
}
