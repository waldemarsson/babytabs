import UIKit

/// Time from iOS to finish something after the app leaves the foreground.
enum BackgroundTime {
    /// Returns the call that gives the time back.
    static func begin() -> () -> Void {
        var id = UIBackgroundTaskIdentifier.invalid
        let end: @MainActor @Sendable () -> Void = {
            guard id != .invalid else { return }
            UIApplication.shared.endBackgroundTask(id)
            id = .invalid
        }
        id = UIApplication.shared.beginBackgroundTask(expirationHandler: end)
        return end
    }
}
