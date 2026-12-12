import BabyTabsCore
import Foundation

/// Reminder notification copy (SWF-69) in the app's language, not the device's: the same per-language
/// String Catalog lookup as `TodayFormat`. Calm by design: no "late", no exclamation marks.
nonisolated struct ReminderContent: Sendable {
    let language: String
    private let bundle: Bundle

    init(language: String) {
        self.language = language
        bundle = Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)) ?? .main
    }

    private func t(_ key: String.LocalizationValue) -> String {
        String(localized: key, bundle: bundle)
    }

    func title(_ kind: ReminderKind) -> String {
        switch kind {
        case .nap: t("Nap window soon")
        case .bedtime: t("Bedtime wind-down")
        case .vitaminD: t("Vitamin D")
        }
    }

    func body(_ reminder: PlannedReminder) -> String {
        let name = genitive(reminder.babyName)
        let start = reminder.window.map { TodayFormat.clockTime($0.windowStart) } ?? ""
        let end = reminder.window.map { TodayFormat.clockTime($0.windowEnd) } ?? ""
        switch reminder.kind {
        case .nap: return t("\(name) next nap window opens around \(start).")
        case .bedtime:
            return reminder.multipleBabies
                ? t("\(name) bedtime is usually around \(start)–\(end). Time to dim the lights.")
                : t("Bedtime is usually around \(start)–\(end). Time to dim the lights.")
        case .vitaminD: return t("\(name) daily vitamin D, when it suits you.")
        }
    }

    /// A lock-screen button's title, by `ReminderAction` identifier.
    func action(_ id: String) -> String {
        switch id {
        case ReminderAction.startSleepId: t("Start sleep")
        case ReminderAction.snoozeId: t("Snooze 15m")
        default: t("Log Vitamin D")
        }
    }

    /// "Elsa's" / "Elsas"; Swedish names ending in s, x or z take no extra s ("Max").
    func genitive(_ name: String) -> String {
        guard language == "sv" else { return "\(name)'s" }
        return ["s", "x", "z"].contains(name.last.map { String($0).lowercased() } ?? "") ? name : "\(name)s"
    }
}
