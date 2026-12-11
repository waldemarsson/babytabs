import BabyTabsCore
import Foundation

/// Reminder notification copy in the app's language (SWF-69).
nonisolated struct ReminderContent: Sendable {
    let language: String

    func title(_ kind: ReminderKind) -> String { kind.rawValue }

    func body(_ reminder: PlannedReminder) -> String { reminder.babyName }

    func action(_ id: String) -> String { id }
}
