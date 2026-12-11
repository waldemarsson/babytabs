import SwiftUI

/// The Sleep Refresh set (SWF-76): one view per capture key, `-direction S -screen <key>`.
struct SleepRefresh: View {
    let screen: String

    static let screens = [
        "today-awake", "today-menu", "today-asleep", "today-night", "sleep-running", "sleep-past", "plan-strip",
        "plan-ring", "plan-whatif", "charts-pattern", "charts-totals", "settings", "lock-reminders", "later-live",
        "later-widgets", "later-noise",
    ]

    var body: some View {
        switch screen {
        case "today-awake": SRToday()
        case "today-menu": SRToday(state: .menu)
        case "today-asleep": SRToday(state: .asleep)
        case "today-night": SRToday(state: .night)
        default: Text(verbatim: "Unknown mockup S-\(screen)")
        }
    }
}
