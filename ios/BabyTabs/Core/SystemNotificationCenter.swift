import Foundation
import UserNotifications

/// `UNUserNotificationCenter` behind `NotificationCenterClient`. Debug builds take
/// `-babytabs-fake-notification-auth granted|denied`, so UI tests never meet the system alert.
final class SystemNotificationCenter: NotificationCenterClient {
    private var center: UNUserNotificationCenter { .current() }
    private let fakeAuthorization: UNAuthorizationStatus?

    init(arguments: [String] = ProcessInfo.processInfo.arguments) {
        #if DEBUG
        if let index = arguments.firstIndex(of: "-babytabs-fake-notification-auth"),
            arguments.indices.contains(index + 1)
        {
            fakeAuthorization = arguments[index + 1] == "granted" ? .authorized : .denied
            return
        }
        #endif
        fakeAuthorization = nil
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        if let fakeAuthorization { return fakeAuthorization }
        return await center.notificationSettings().authorizationStatus
    }

    func requestAuthorization() async -> Bool {
        if let fakeAuthorization { return fakeAuthorization == .authorized }
        return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func pendingRequests() async -> [UNNotificationRequest] { await center.pendingNotificationRequests() }

    func deliveredIdentifiers() async -> [String] {
        await center.deliveredNotifications().map(\.request.identifier)
    }

    func add(_ request: UNNotificationRequest) async throws { try await center.add(request) }
    func removePending(_ identifiers: [String]) {
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }
    func removeDelivered(_ identifiers: [String]) { center.removeDeliveredNotifications(withIdentifiers: identifiers) }
    func setCategories(_ categories: Set<UNNotificationCategory>) { center.setNotificationCategories(categories) }
}
