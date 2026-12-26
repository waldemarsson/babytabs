import BabyTabsCore
import Foundation
import UserNotifications

/// The parent station's notifications (SWF-155). The backup is always scheduled a little ahead and pushed
/// forward while contact lasts, so it fires by itself when iOS suspends or ends the app.
final class MonitorNotifier {
    nonisolated static let alarmId = "monitor.alarm"
    nonisolated static let backupId = "monitor.backup"
    nonisolated static let batteryId = "monitor.battery"
    nonisolated static let endedId = "monitor.ended"
    /// Marks a monitor notification, so a tap finds its way (`ReminderAction`).
    nonisolated static let userInfoKey = "monitor"

    /// Under 30 s, so the backup arrives within that from the last contact.
    static let backupDelay: TimeInterval = 28
    /// Contact comes every 2 s; rescheduling that often all night would only cost battery.
    static let backupInterval: TimeInterval = 10

    private let center: (any NotificationCenterClient)?
    private let language: () -> String
    private var backupAt: TimeInterval?
    /// One request at a time: a stop must never be overtaken by the backup it cancels.
    private var tail: Task<Void, Never>?

    init(center: (any NotificationCenterClient)?, language: @escaping () -> String) {
        self.center = center
        self.language = language
    }

    /// Asks iOS once; `false` when a closed app can't alert.
    func requestAuthorization() async -> Bool {
        guard let center else { return false }
        if await center.authorizationStatus() == .notDetermined { _ = await center.requestAuthorization() }
        return await isAuthorized()
    }

    func isAuthorized() async -> Bool {
        guard let center else { return false }
        return switch await center.authorizationStatus() {
        case .authorized, .provisional, .ephemeral: true
        default: false
        }
    }

    // MARK: Backup

    /// The station was heard at `time`.
    func contact(at time: TimeInterval) {
        if let backupAt, time - backupAt < Self.backupInterval { return }
        // An earlier one may have fired while iOS kept the app from running.
        if backupAt == nil { enqueue { $0.removeDelivered([Self.backupId]) } }
        backupAt = time
        let content = content(
            title: t("Monitoring has stopped"), body: t("You can't hear the room. Open BabyTabs to listen again."),
            isUrgent: true)
        add(
            Self.backupId, content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: Self.backupDelay, repeats: false))
    }

    /// The app has told the parent itself, or nothing is being monitored any more.
    func cancelBackup() {
        backupAt = nil
        enqueue {
            $0.removePending([Self.backupId])
            $0.removeDelivered([Self.backupId])
        }
    }

    // MARK: Alarms

    func alarm(_ alarm: MonitorSession.Alarm, babyName: String) {
        let content =
            switch alarm {
            case .connectionLost:
                content(
                    title: t("Lost contact with \(babyName)'s room"),
                    body: t("You can't hear the room right now. BabyTabs is trying to reconnect."), isUrgent: true)
            case .microphonePaused:
                content(
                    title: t("The microphone in \(babyName)'s room is paused"),
                    body: t("Open BabyTabs on the iPhone in the room to start it again."), isUrgent: true)
            }
        add(Self.alarmId, content)
    }

    func clearAlarm() { remove([Self.alarmId]) }

    func battery(percent: Int, babyName: String) {
        add(
            Self.batteryId,
            content(
                title: t("Low battery in \(babyName)'s room"),
                body: t("The iPhone in the room has \(percent)% left. Connect it to a charger."), isUrgent: true))
    }

    /// Monitoring ended without anyone here asking for it: one calm notification.
    func ended(byHousehold: Bool) {
        add(
            Self.endedId,
            content(
                title: t("The baby monitor has ended"),
                body: byHousehold
                    ? t("The household or baby it was monitoring is no longer on this iPhone.")
                    : t("It was stopped on the iPhone in the room"),
                isUrgent: false))
    }

    func clearAll() {
        cancelBackup()
        remove([Self.alarmId, Self.batteryId, Self.endedId])
    }

    /// Waits until everything asked for so far has reached the notification center.
    func settle() async { await tail?.value }

    // MARK: Requests

    private func add(
        _ id: String, _ content: UNNotificationContent, trigger: UNNotificationTrigger? = nil
    ) {
        enqueue { try? await $0.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger)) }
    }

    private func remove(_ ids: [String]) {
        enqueue {
            $0.removePending(ids)
            $0.removeDelivered(ids)
        }
    }

    private func enqueue(_ work: @escaping (any NotificationCenterClient) async -> Void) {
        guard let center else { return }
        tail = Task { [tail] in
            await tail?.value
            await work(center)
        }
    }

    private func content(title: String, body: String, isUrgent: Bool) -> UNNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.interruptionLevel = isUrgent ? .timeSensitive : .active
        content.threadIdentifier = Self.userInfoKey
        content.userInfo = [Self.userInfoKey: true]
        return content
    }

    /// In the app's language, like `ReminderContent`.
    private func t(_ key: String.LocalizationValue) -> String {
        let bundle = Bundle.main.path(forResource: language(), ofType: "lproj").flatMap(Bundle.init(path:)) ?? .main
        return String(localized: key, bundle: bundle)
    }
}
