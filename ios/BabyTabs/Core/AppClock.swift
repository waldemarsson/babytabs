import Foundation

/// The app's wall clock. Debug builds can start it at a fixed instant with
/// `-babytabs-now <ISO8601>` (it keeps ticking from there), so UI tests and screenshots of
/// time-of-day features don't depend on when they run.
nonisolated enum AppClock {
    static let offset: TimeInterval = {
        #if DEBUG
        if let value = UserDefaults.standard.string(forKey: "babytabs-now"),
            let start = try? Date(value, strategy: .iso8601)
        {
            return start.timeIntervalSinceNow
        }
        #endif
        return 0
    }()

    @Sendable static func now() -> Date { Date().addingTimeInterval(offset) }

    /// Debug UI tests (`-babytabs-ui-test`) turn off animations and the 1 Hz re-render of elapsed
    /// times: both keep the app from going idle, which XCUITest waits for before every query and tap.
    static let isUITest: Bool = {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-babytabs-ui-test")
        #else
        return false
        #endif
    }()
}
