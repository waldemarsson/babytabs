import Foundation

/// The App Group BabyTabs shares with its widget extension (SWF-73): the SwiftData store and the
/// caregiver's settings live in its container so both processes read the same data.
nonisolated enum AppGroup {
    static let identifier = "group.com.narvallabs.babytabs"

    /// `nil` when the entitlement or provisioning profile is missing the group.
    static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
    }
}
