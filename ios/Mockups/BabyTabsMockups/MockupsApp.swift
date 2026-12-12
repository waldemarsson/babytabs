import SwiftUI

/// Launch with `-direction A|B|C|D -screen today|breastfeed|charts` (UserDefaults argument domain) to
/// open one mockup full screen, as `scripts/capture.sh` does, or `-direction S -screen <key> [-lang sv]`
/// for the Sleep Refresh set (`scripts/capture-sleep.sh`), or `-direction T -screen <variant>-<state>` for
/// Today sleep (`scripts/capture-today-sleep.sh`); without them a picker lists them all.
@main
struct MockupsApp: App {
    var body: some Scene {
        WindowGroup {
            let defaults = UserDefaults.standard
            if let direction = defaults.string(forKey: "direction"), let screen = defaults.string(forKey: "screen") {
                Mockup(direction: direction, screen: screen)
            } else {
                MockupPicker()
            }
        }
    }
}

struct Mockup: View {
    let direction: String
    let screen: String

    var body: some View {
        switch (direction, screen) {
        case ("A", "today"): SystemToday()
        case ("A", "breastfeed"): SystemToday(feedSheet: true)
        case ("A", "charts"): SystemToday(tab: .charts)
        case ("B", "today"): NativeToday()
        case ("B", "breastfeed"): NativeBreastfeed()
        case ("B", "charts"): NativeCharts()
        case ("C", "today"): JournalHome()
        case ("C", "breastfeed"): JournalHome(feedRunning: true)
        case ("C", "charts"): JournalHome(mode: .trends)
        case ("D", "today"): HybridToday()
        case ("D", "breastfeed"): HybridToday(feedRunning: true)
        case ("D", "charts"): NativeCharts(tint: Sample.Kind.sleep.soft)
        case ("S", _): SleepRefresh(screen: screen)
        case ("T", _):
            if let mockup = TodaySleep(screen: screen) { mockup } else { Text(verbatim: "Unknown mockup T-\(screen)") }
        default: Text(verbatim: "Unknown mockup \(direction)-\(screen)")
        }
    }
}

private struct MockupPicker: View {
    var body: some View {
        NavigationStack {
            List {
                ForEach(
                    [
                        ("A", "A′ · System, compact"), ("B", "B′ · Current, made native"), ("C", "C′ · Timeline-first"),
                        ("D", "D · B′ × C′"),
                    ], id: \.0
                ) { direction, name in
                    Section(name) {
                        ForEach(["today", "breastfeed", "charts"], id: \.self) { screen in
                            NavigationLink(screen.capitalized) {
                                Mockup(direction: direction, screen: screen).toolbar(.hidden, for: .navigationBar)
                            }
                        }
                    }
                }
                Section("S · Sleep Refresh") {
                    ForEach(SleepRefresh.screens, id: \.self) { screen in
                        NavigationLink(screen) {
                            Mockup(direction: "S", screen: screen).toolbar(.hidden, for: .navigationBar)
                        }
                    }
                }
                Section("T · Today sleep") {
                    ForEach(TodaySleep.screens, id: \.self) { screen in
                        NavigationLink(screen) {
                            Mockup(direction: "T", screen: screen).toolbar(.hidden, for: .navigationBar)
                        }
                    }
                }
            }
            .navigationTitle("Mockups")
        }
    }
}
