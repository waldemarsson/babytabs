import Foundation

/// The app's wall clock. Debug builds can start it at a fixed instant with
/// `-babytabs-now <ISO8601>` (it keeps ticking from there), so UI tests and screenshots of
/// time-of-day features don't depend on when they run.
nonisolated enum AppClock {
    static let offset: TimeInterval = {
        #if DEBUG
        if let value = UserDefaults.standard.string(forKey: "babytabs-now"),
           let start = try? Date(value, strategy: .iso8601) {
            return start.timeIntervalSinceNow
        }
        #endif
        return 0
    }()

    @Sendable static func now() -> Date { Date().addingTimeInterval(offset) }
}
