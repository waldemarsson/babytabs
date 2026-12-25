import BabyTabsCore
import Foundation
import UserNotifications

/// What a tap on a reminder or one of its buttons asks for (SWF-69).
enum ReminderAction {
    case startSleep(babyId: UUID)
    case logVitaminD(babyId: UUID)
    /// The same content again in 15 minutes.
    case snooze(UNNotificationContent)
    /// The notification body: Today with that baby selected.
    case open(babyId: UUID)
    /// A baby monitor notification (SWF-155), which belongs to no baby.
    case openMonitor

    nonisolated static let startSleepId = "start-sleep"
    nonisolated static let snoozeId = "snooze"
    nonisolated static let logVitaminDId = "log-vitamin-d"

    /// `nil` for a dismissal or a notification that isn't a reminder.
    init?(actionIdentifier: String, content: UNNotificationContent) {
        if content.userInfo[MonitorNotifier.userInfoKey] != nil {
            guard actionIdentifier == UNNotificationDefaultActionIdentifier else { return nil }
            self = .openMonitor
            return
        }
        guard let raw = content.userInfo["babyId"] as? String, let babyId = UUID(uuidString: raw) else { return nil }
        switch actionIdentifier {
        case Self.startSleepId: self = .startSleep(babyId: babyId)
        case Self.logVitaminDId: self = .logVitaminD(babyId: babyId)
        case Self.snoozeId: self = .snooze(content)
        case UNNotificationDefaultActionIdentifier: self = .open(babyId: babyId)
        default: return nil
        }
    }
}

/// The notification center's delegate, set before launch finishes so a tap that launched the app
/// isn't missed. Actions that arrive before the session exists wait for it, like `ShareAcceptance`;
/// with the store failed to open they are dropped.
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate {
    var session: AppSession? {
        didSet { if session != nil { flush() } }
    }
    var storeFailed = false
    private var waiting: [ReminderAction] = []
    private var flushing: Task<Void, Never>?

    func route(_ action: ReminderAction) async {
        if storeFailed { return }
        guard let session else {
            waiting.append(action)
            return
        }
        await session.handleReminder(action)
    }

    /// Waits for queued actions to be applied.
    func settle() async { await flushing?.value }

    private func flush() {
        let queued = waiting
        waiting = []
        guard !queued.isEmpty, let session else { return }
        flushing = Task {
            for action in queued { await session.handleReminder(action) }
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let content = response.notification.request.content
        guard let action = ReminderAction(actionIdentifier: response.actionIdentifier, content: content) else { return }
        await route(action)
    }

    /// In the foreground a reminder still shows as a banner.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions
    {
        [.banner, .list, .sound]
    }
}

/// Launch work that must not wait for a window: a silent push wakes the app with no scene, and
/// sync and the reminders still have to run (SWF-69).
enum AppLaunch {
    static let router = NotificationRouter()
    /// Set by `BabyTabsApp.init`, which runs before `didFinishLaunching`, or by `didFinishLaunching`
    /// itself on a background launch without it.
    static var bootstrap: AppBootstrap?

    /// The Live Activity's Stop sleep button; with the store failed to open there is nothing to stop.
    static func stopSleep(eventId: String) async {
        await bootstrap?.session?.stopSleepFromLiveActivity(eventId: eventId)
    }

    /// The widget's Start / Stop sleep button; with the store failed to open, the widget shows what is there.
    static func toggleSleep(babyId: String, stopEventId: String?) async {
        guard let session = bootstrap?.session else { return WidgetKitReloader().reloadSleepWidgets() }
        await session.toggleSleepFromWidget(babyId: babyId, stopEventId: stopEventId)
    }

    /// Idempotent: `didFinishLaunching` calls it, and so does the window after a storage retry.
    static func start(_ bootstrap: AppBootstrap?, router: NotificationRouter = router) {
        guard let bootstrap else { return }
        guard let session = bootstrap.session else {
            router.storeFailed = true
            return
        }
        router.storeFailed = false
        if router.session !== session { router.session = session }
        Task {
            await session.start()
            #if DEBUG
            let arguments = ProcessInfo.processInfo.arguments
            if let index = arguments.firstIndex(of: "-babytabs-reminder-demo"), arguments.indices.contains(index + 1),
                let kind = ReminderKind(rawValue: arguments[index + 1])
            {
                await session.reminders?.scheduleDemo(kind)
            }
            await session.monitor.startFromLaunchArguments(arguments, babyId: session.selectedBaby?.id)
            #endif
        }
    }
}
