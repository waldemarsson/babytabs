import SwiftUI

/// Launch with `-direction A|B|C -screen today|breastfeed|charts` (UserDefaults argument domain) to
/// open one mockup full screen, as `scripts/capture.sh` does; without them a picker lists all nine.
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
        case ("B", "today"): GlassToday()
        case ("B", "breastfeed"): GlassBreastfeed()
        case ("B", "charts"): GlassCharts()
        case ("C", "today"): JournalHome()
        case ("C", "breastfeed"): JournalHome(feedRunning: true)
        case ("C", "charts"): JournalHome(mode: .trends)
        default: Text(verbatim: "Unknown mockup \(direction)-\(screen)")
        }
    }
}

private struct MockupPicker: View {
    var body: some View {
        NavigationStack {
            List {
                ForEach([("A", "System"), ("B", "Glass"), ("C", "Journal")], id: \.0) { direction, name in
                    Section("\(direction) · \(name)") {
                        ForEach(["today", "breastfeed", "charts"], id: \.self) { screen in
                            NavigationLink(screen.capitalized) {
                                Mockup(direction: direction, screen: screen).toolbar(.hidden, for: .navigationBar)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Mockups")
        }
    }
}
