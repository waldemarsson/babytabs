import ActivityKit
import Foundation

/// A running sleep's Live Activity (SWF-73). Everything that can change while the sleep runs —
/// start time, name, nap or night, the wake window and the copy in the app's own language — is in
/// `ContentState`, so an edit updates the activity in place.
nonisolated struct SleepActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable, Sendable {
        var babyName: String
        var startedAt: Date
        var expectedWakeStart: Date?
        var expectedWakePoint: Date?
        var expectedWakeEnd: Date?
        var multipleBabies: Bool
        /// "Elsa is sleeping".
        var headerTitle: String
        /// "Nap 3 · since 14:12" / "Night sleep · since 21:02".
        var subtitle: String
        /// "Elsa · Nap" / "Elsa · Night".
        var expandedLeadingLabel: String
        /// "14:12", under the start of the wake bar.
        var startClockLabel: String
        /// "Wake 15:00–15:30", under the end of the wake bar.
        var wakeWindowLabel: String?
        /// "Asleep" with one baby, the baby's name with more.
        var watchTitle: String
        /// "wake ~15:00".
        var watchWakeLabel: String?
        var stopButtonTitle: String
    }

    /// The sleep event's id: one activity per running sleep.
    var eventId: String
    var babyId: String
}
