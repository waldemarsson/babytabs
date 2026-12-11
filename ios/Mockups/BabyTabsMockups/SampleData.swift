import SwiftUI

/// One realistic Saturday for one baby and two caregivers, frozen at 14:30, the same in every
/// direction so the mockups compare like for like. English only, static (spec D6).
enum Sample {
    static let now = "14:30"
    static let babyName = "Elsa"
    static let babyAge = "9 weeks"
    static let greeting = "Good afternoon"
    static let dayLabel = "Today, Dec 6"
    static let weekday = "Saturday, December 6"

    // Running state on Today: awake, with the last sleep.
    static let awakeFor = "1h 50m"
    static let awakeSince = "12:40"
    static let lastFeed = "Bottle · 120 ml"
    static let lastFeedAgo = "1h ago"
    static let nextBreast = "Right"
    static let lastDiaper = "Small Pee"
    static let lastDiaperAgo = "45m ago"
    static let vitaminDBy = "Ann"
    static let vitaminDAt = "09:10"

    // The development card.
    static let weekNote = "Week 9"
    static let weekNoteName = "Discovering hands"
    static let leap = "Leap 3 · starts in 5 days"

    // Day totals.
    static let sleepTotal = "7h 10m"
    static let sleepCount = "3 sleeps"
    static let feedTotal = "18m · 210 ml"
    static let feedCount = "3 feeds"
    static let diaperTotal = "2"
    static let diaperBreakdown = "2 pee · 1 poop"

    /// Newest first, as in the app's timeline.
    static let timeline: [Event] = [
        Event(time: "13:45", kind: .diaper, text: "Small Pee", by: "B"),
        Event(time: "13:30", kind: .bottle, text: "120 ml", by: "B"),
        Event(time: "12:50", kind: .breastfeed, text: "18m · L10/R8", by: "A"),
        Event(time: "11:30", kind: .sleep, text: "2 naps · 1h 0m", by: "B", end: "12:40"),
        Event(time: "09:10", kind: .vitaminD, text: "5 drops", by: "A"),
        Event(time: "07:20", kind: .diaper, text: "Large Both", by: "A"),
        Event(time: "07:05", kind: .bottle, text: "90 ml", by: "A"),
        Event(time: "22:00", kind: .sleep, text: "8h 10m (6h 10m today)", by: "A", end: "06:10", note: "prev. day"),
    ]

    // The running breastfeed: started on the right at 14:12, switched to the left at 14:20.
    static let feedTimer = "10:24"
    static let feedSide = "Left"
    static let feedOtherSide = "Right"
    static let feedTotalRunning = "18 min"
    static let feedStarted = "14:12"
    static let segments: [(side: String, minutes: String)] = [("Left", "10 min"), ("Right", "8 min")]

    // Sleep, the last 7 days (today partial), in hours.
    static let sleepDays: [Day] = [
        Day(label: "Sun", date: "Nov 30", hours: 14.3),
        Day(label: "Mon", date: "Dec 1", hours: 13.6),
        Day(label: "Tue", date: "Dec 2", hours: 15.1),
        Day(label: "Wed", date: "Dec 3", hours: 14.0),
        Day(label: "Thu", date: "Dec 4", hours: 13.4),
        Day(label: "Fri", date: "Dec 5", hours: 14.7),
        Day(label: "Sat", date: "Dec 6", hours: 7.2),
    ]
    static let sleepAverage = "14h 11m"
    static let sleepRange = "Nov 30 – Dec 5"

    struct Event: Identifiable {
        let id = UUID()
        let time: String
        let kind: Kind
        let text: String
        let by: String
        var end: String?
        var note: String?
    }

    struct Day: Identifiable {
        var id: String { date }
        let label: String
        let date: String
        let hours: Double
    }

    enum Kind: CaseIterable {
        case sleep, breastfeed, bottle, diaper, vitaminD

        var name: String {
            switch self {
            case .sleep: "Sleep"
            case .breastfeed: "Breast"
            case .bottle: "Bottle"
            case .diaper: "Diaper"
            case .vitaminD: "Vitamin D"
            }
        }

        var symbol: String {
            switch self {
            case .sleep: "moon.zzz.fill"
            case .breastfeed: "circle.circle.fill"
            case .bottle: "waterbottle.fill"
            case .diaper: "humidity.fill"
            case .vitaminD: "sun.max.fill"
            }
        }
    }
}

enum ChartType: String, CaseIterable, Identifiable {
    case weight = "Weight"
    case sleep = "Sleep"
    case breastfeed = "Breastfeed"
    var id: Self { self }
}

enum ChartRange: String, CaseIterable, Identifiable {
    case seven = "7 days"
    case thirty = "30 days"
    case ninety = "90 days"
    var id: Self { self }
    var short: String {
        switch self {
        case .seven: "7D"
        case .thirty: "30D"
        case .ninety: "90D"
        }
    }
}

/// The current app's sage, kept as the brand tint in A and B (spec D5).
extension Color {
    static let sage = Color(red: 0x8f / 255, green: 0xb8 / 255, blue: 0xa8 / 255)
    static let peach = Color(red: 0xe3 / 255, green: 0xa0 / 255, blue: 0x72 / 255)
}
