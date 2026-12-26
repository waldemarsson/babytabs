import BabyTabsCore
import Foundation

/// The development copy in one UI language (PWA `leaps.*` and `development.*`), from the String
/// Catalog's `en`/`sv` tables like `TodayFormat`. Keys are dotted because the catalogue copy is
/// addressed by entry (`development.notes.week9.name`), and a few English strings are shared by
/// differently translated Swedish ones ("Coming up").
nonisolated struct DevelopmentFormat: Sendable {
    let language: String
    private let bundle: Bundle

    init(language: String) {
        self.language = language
        bundle = Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)) ?? .main
    }

    func t(_ key: String) -> String {
        bundle.localizedString(forKey: key, value: nil, table: nil)
    }

    private func t(_ key: String, _ arguments: any CVarArg...) -> String {
        String(format: t(key), locale: locale, arguments: arguments)
    }

    private var locale: Locale { Locale(identifier: language == "sv" ? "sv-SE" : "en-US") }

    // MARK: Notes

    /// From the entry's own unit and value, never from the baby's age (the catalogue counts mean
    /// months, the header calendar ones).
    func noteLabel(_ note: DevelopmentNote) -> String {
        note.unit == .week ? t("development.weekLabel %lld", note.value) : t("development.monthLabel %lld", note.value)
    }

    func noteName(_ note: DevelopmentNote) -> String { t("development.notes.\(note.key).name") }
    func noteBody(_ note: DevelopmentNote) -> String { t("development.notes.\(note.key).body") }

    /// Now's heading: "Now, week 10", or "Now" when only a leap is going on.
    func nowHeading(_ note: DevelopmentNote?) -> String {
        guard let note else { return t("development.overview.now") }
        return note.unit == .week
            ? t("development.overview.nowWeek %lld", note.value) : t("development.overview.nowMonth %lld", note.value)
    }

    /// The ✕ on Today's line, for VoiceOver; `note` is nil when only a leap shows.
    func hideLine(_ note: DevelopmentNote?) -> String {
        switch note?.unit {
        case .week: t("development.hideWeek")
        case .month: t("development.hideMonth")
        case nil: t("development.hide")
        }
    }

    // MARK: Leaps

    func leapNumbered(_ number: Int) -> String { t("leaps.numbered %lld", number) }
    func leapName(_ number: Int) -> String { t("leaps.catalogue.leap\(number).name") }
    func leapDescription(_ number: Int) -> String { t("leaps.catalogue.leap\(number).description") }
    func leapDetail(_ number: Int) -> String { t("leaps.catalogue.leap\(number).detail") }

    /// The right side of a leap: when it starts while it is still to come, otherwise where it stands.
    func status(_ leap: LeapState) -> String {
        switch leap.status {
        case .upcoming: DevelopmentNotes.atStart(ofLeap: leap.number).map(noteLabel) ?? ""
        case .ongoing: t("leaps.status.ongoing")
        case .past: t("leaps.status.past")
        case .inProgress: t("leaps.status.inProgress")
        case .completed: t("leaps.status.completed")
        }
    }

    /// The one cycling action: started → done → cleared.
    func action(for status: LeapStatus) -> String {
        switch status {
        case .inProgress: t("leaps.actions.markCompleted")
        case .completed: t("leaps.actions.clearMark")
        default: t("leaps.actions.markInProgress")
        }
    }

    /// "Jul 29, 2026 – Aug 2, 2026", or "From Mar 25, 2027" for an open-ended leap; dates like the
    /// baby list's birth date (spec D2).
    func range(_ leap: LeapState) -> String {
        guard let end = leap.endsOn else { return t("leaps.overview.openEndedRange %@", date(leap.startsOn)) }
        return t("leaps.overview.dateRange %@ %@", date(leap.startsOn), date(end))
    }

    func markedBy(_ name: String) -> String { t("leaps.overview.markedBy %@", name) }

    /// The Today card's leap line: `daysUntilStart` goes negative once the window has opened.
    func leapTiming(daysUntilStart days: Int) -> String {
        if days > 0 { return days == 1 ? t("leaps.card.startsTomorrow") : t("leaps.card.startsInDays %lld", days) }
        if days == 0 { return t("leaps.card.startsToday") }
        switch -days {
        case 0: return t("leaps.card.startedToday")
        case 1: return t("leaps.card.startedYesterday")
        case let ago: return t("leaps.card.startedDaysAgo %lld", ago)
        }
    }

    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func date(_ value: String) -> String {
        guard let day = AppTimeZone.utcMidnight(value) else { return value }
        return day.formatted(
            Date.FormatStyle(locale: locale, calendar: Self.utc, timeZone: Self.utc.timeZone).month(.abbreviated).day()
                .year())
    }
}
