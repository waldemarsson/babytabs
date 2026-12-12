import BabyTabsCore
import CloudKit
import Foundation
import SwiftData
import UserNotifications

@testable import BabyTabs

/// An in-memory `UNUserNotificationCenter`: requests stay pending until a test delivers them.
@MainActor
final class FakeNotificationCenter: NotificationCenterClient {
    var status: UNAuthorizationStatus
    var grantsOnRequest: Bool
    private(set) var authorizationRequests = 0
    private(set) var pending: [UNNotificationRequest] = []
    var delivered: [String] = []
    private(set) var categories: Set<UNNotificationCategory> = []
    /// Every call into the center, so tests can check a default install leaves it alone.
    private(set) var calls = 0

    init(status: UNAuthorizationStatus = .authorized, grantsOnRequest: Bool = true) {
        self.status = status
        self.grantsOnRequest = grantsOnRequest
    }

    var pendingIds: Set<String> { Set(pending.map(\.identifier)) }

    func request(_ id: String) -> UNNotificationRequest? { pending.first { $0.identifier == id } }

    /// iOS moves a fired request from pending to delivered.
    func deliver(_ id: String) {
        pending.removeAll { $0.identifier == id }
        delivered.append(id)
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        calls += 1
        return status
    }

    func requestAuthorization() async -> Bool {
        authorizationRequests += 1
        status = grantsOnRequest ? .authorized : .denied
        return grantsOnRequest
    }

    func pendingRequests() async -> [UNNotificationRequest] {
        calls += 1
        return pending
    }
    func deliveredIdentifiers() async -> [String] {
        calls += 1
        return delivered
    }

    func add(_ request: UNNotificationRequest) async throws {
        pending.removeAll { $0.identifier == request.identifier }
        pending.append(request)
    }

    func removePending(_ identifiers: [String]) {
        calls += 1
        pending.removeAll { identifiers.contains($0.identifier) }
    }
    func removeDelivered(_ identifiers: [String]) { delivered.removeAll { identifiers.contains($0) } }
    func setCategories(_ categories: Set<UNNotificationCategory>) {
        calls += 1
        self.categories = categories
    }
}

/// A session with reminders on a fake center, a movable clock and two weeks of regular sleep.
@MainActor
final class ReminderTestEnv {
    final class Clock {
        var now: Date
        init(_ now: Date) { self.now = now }
    }

    static let day = "2026-12-11"
    let clock: Clock
    let env: LocalTestEnv
    let center: FakeNotificationCenter
    let session: AppSession
    let baby: Baby

    var store: LocalStore { env.store }
    var reminders: ReminderScheduler { session.reminders! }

    /// Awake since 10:15 (a 09:00 nap) at 10:30 Stockholm by default.
    init(
        at hhmm: String = "10:30", status: UNAuthorizationStatus = .authorized, language: String = "en",
        sync: Bool = false
    ) throws {
        let clock = Clock(SleepFixture.at(Self.day, hhmm))
        self.clock = clock
        env = try LocalTestEnv(language: language, now: { clock.now })
        center = FakeNotificationCenter(status: status)
        let manager =
            sync ? CloudSyncManager(store: env.store, transports: [:], accountStatus: { .noAccount }) : nil
        session = AppSession(store: env.store, profile: env.profile, sync: manager, notifications: center)
        baby = try env.seedBaby(name: "Elsa", birthDate: "2026-06-01")
        for sleep in SleepFixture.regularDays(before: Self.day, count: 14) + [
            SleepFixture.sleep(Self.day, "09:00", "10:15")
        ] {
            try insert(.sleep, baby: baby.id, sleep.start, sleep.end, context: env.store.context)
        }
    }

    func id(_ kind: ReminderKind, _ baby: Baby? = nil, date: String? = nil) -> String {
        ReminderPlanner.id(kind, babyId: (baby ?? self.baby).id, date: date)
    }

    func enable(_ settings: ReminderSettings) async {
        env.profile.setReminders(settings)
        await reminders.settle()
    }

    /// Another caregiver's change, saved the way sync saves it (not echoed as a local change),
    /// then announced through `CloudSyncManager.onRemoteChange`.
    func remoteInsert(_ type: LocalEventType, start: Date, end: Date?) async throws {
        try insert(type, baby: baby.id, start, end, context: ModelContext(env.container))
        session.sync?.onRemoteChange()
        await reminders.settle()
    }

    private func insert(_ type: LocalEventType, baby: UUID, _ start: Date, _ end: Date?, context: ModelContext) throws {
        context.insert(
            StoredEvent(
                babyId: baby, type: type.rawValue, startTime: start, endTime: end, createdAt: start, updatedAt: start,
                loggedByName: "Sam", dataJSON: "{}"))
        try context.save()
    }
}
