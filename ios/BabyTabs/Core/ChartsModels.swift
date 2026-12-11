import Foundation

/// One logged weight (`WeightResponse`): a calendar date and no time.
nonisolated struct Weight: Decodable, Equatable, Sendable, Identifiable {
    let id: String
    /// `yyyy-MM-dd`.
    let measuredOn: String
    let grams: Int
    var notes: String?
    var loggedByName: String?
}

/// One Stockholm day's total from `/feeds/breast/history` or `/sleep/history`.
nonisolated struct DailyDuration: Decodable, Equatable, Sendable {
    /// `yyyy-MM-dd`.
    let date: String
    let totalMinutes: Int
}

/// The history range the two bar charts offer; the backend accepts only these.
nonisolated enum HistoryDays: Int, CaseIterable, Sendable {
    case seven = 7
    case thirty = 30
    case ninety = 90
}

/// Chart axis dates (PWA `formatAxisDate`/`formatShortDate`): a `yyyy-MM-dd` string read and
/// formatted at UTC in the app language, so no device zone can shift the day.
nonisolated enum ChartDate {
    static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    static func date(_ value: String) -> Date? {
        guard let m = value.wholeMatch(of: /([0-9]{4})-([0-9]{2})-([0-9]{2})/) else { return nil }
        return utc.date(from: DateComponents(year: Int(m.1), month: Int(m.2), day: Int(m.3)))
    }

    /// "Jul 1" (`en`), "1 juli" (`sv`).
    static func short(_ value: String, language: String) -> String {
        guard let date = date(value) else { return value }
        return date.formatted(
            Date.FormatStyle(locale: locale(language), calendar: utc, timeZone: utc.timeZone).month(.abbreviated).day())
    }

    /// "Jul 1, 2026" / "1 juli 2026" (PWA `formatBirthDate`).
    static func long(_ value: String, language: String) -> String {
        guard let date = date(value) else { return value }
        return date.formatted(
            Date.FormatStyle(locale: locale(language), calendar: utc, timeZone: utc.timeZone).month(.abbreviated).day()
                .year())
    }

    private static func locale(_ language: String) -> Locale {
        Locale(identifier: language == "sv" ? "sv-SE" : "en-US")
    }
}
