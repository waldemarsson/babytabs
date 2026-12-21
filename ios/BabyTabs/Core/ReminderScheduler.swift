import BabyTabsCore
import Foundation
import Observation
import UserNotifications

/// The parts of `UNUserNotificationCenter` reminders use, so tests can fake it.
protocol NotificationCenterClient: AnyObject {
    func authorizationStatus() async -> UNAuthorizationStatus
    func requestAuthorization() async -> Bool
    func pendingRequests() async -> [UNNotificationRequest]
    func deliveredIdentifiers() async -> [String]
    func add(_ request: UNNotificationRequest) async throws
    func removePending(_ identifiers: [String])
    func removeDelivered(_ identifiers: [String])
    func setCategories(_ categories: Set<UNNotificationCategory>)
}

/// Keeps this iPhone's pending reminders equal to what `ReminderPlanner` wants (SWF-69), after every
/// local write, synced change, activation and settings change. Delivered reminders that a started
/// sleep or a logged dose made moot are removed too.
@Observable
final class ReminderScheduler {
    static let ledgerKey = "babytabs-reminder-ledger"
    /// This iPhone has had a reminder on (or a snooze) since the last cleanup; until then a refresh
    /// leaves the notification center alone.
    static let usedKey = "babytabs-reminder-used"
    static let sleepCategory = "sleep-reminder"
    static let vitaminDCategory = "vitamind-reminder"

    private(set) var authorization: UNAuthorizationStatus = .notDetermined

    @ObservationIgnored let center: any NotificationCenterClient
    @ObservationIgnored private let store: LocalStore
    @ObservationIgnored private let profile: LocalProfileStore
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var refreshAgain = false
    @ObservationIgnored private var registeredLanguage: String?

    init(center: any NotificationCenterClient, store: LocalStore, profile: LocalProfileStore) {
        self.center = center
        self.store = store
        self.profile = profile
    }

    var isDenied: Bool { authorization == .denied }

    /// Coalesces a burst of changes (a sync batch, a write and its activation) into one refresh.
    func setNeedsRefresh() {
        guard refreshTask == nil else {
            refreshAgain = true
            return
        }
        refreshTask = Task { [weak self] in
            guard let self else { return }
            repeat {
                refreshAgain = false
                await refresh()
            } while refreshAgain
            refreshTask = nil
        }
    }

    /// Waits until no refresh is running or queued.
    func settle() async {
        while let task = refreshTask { await task.value }
    }

    /// Asks iOS once, the first time a reminder is turned on; `false` when notifications are off.
    func requestAuthorization() async -> Bool {
        authorization = await center.authorizationStatus()
        if authorization == .notDetermined {
            _ = await center.requestAuthorization()
            authorization = await center.authorizationStatus()
        }
        return Self.allows(authorization)
    }

    func updateAuthorization() async {
        authorization = await center.authorizationStatus()
    }

    /// One copy of a delivered reminder in 15 minutes; refreshes drop it once moot.
    func snooze(_ content: UNNotificationContent) async {
        guard let raw = content.userInfo["kind"] as? String, let kind = ReminderKind(rawValue: raw),
            let babyId = (content.userInfo["babyId"] as? String).flatMap(UUID.init(uuidString:)),
            let copy = content.mutableCopy() as? UNMutableNotificationContent
        else { return }
        let fire = store.now().addingTimeInterval(Double(ReminderPlanner.snoozeMinutes) * 60)
        copy.userInfo["fireAt"] = fire.timeIntervalSince1970
        let request = UNNotificationRequest(
            identifier: ReminderPlanner.snoozeId(kind, babyId: babyId), content: copy, trigger: Self.trigger(fire))
        try? await center.add(request)
        profile.defaults.set(true, forKey: Self.usedKey)
    }

    func refresh() async {
        // A default install (every reminder off, never used) makes no notification-center calls:
        // refresh runs after every save (review M1).
        let used = profile.defaults.bool(forKey: Self.usedKey)
        guard profile.reminders.anyOn || used else { return }
        if profile.reminders.anyOn, !used { profile.defaults.set(true, forKey: Self.usedKey) }
        registerCategories()
        authorization = await center.authorizationStatus()
        let now = store.now()
        let pending = await center.pendingRequests().filter { ReminderPlanner.parse($0.identifier) != nil }
        let delivered = await center.deliveredIdentifiers().filter { ReminderPlanner.parse($0) != nil }
        let settings = profile.reminders
        let active = Self.allows(authorization) && settings.anyOn
        // Every baby's sleep log and today's dose, read only when something can use them: this runs
        // after every write, and with reminders off (the default) there is nothing to plan.
        let babies = active || !delivered.isEmpty ? reminderBabies() : []
        let preferences = (try? store.household())?.preferences

        var wanted: [PlannedReminder] = []
        var keptSnoozes: Set<String> = []
        if active {
            keptSnoozes = Set(
                pending.map(\.identifier).filter { id in
                    guard let parsed = ReminderPlanner.parse(id), parsed.snooze else { return false }
                    let on = parsed.kind == .vitaminD ? settings.vitaminD : settings.napHeadsUp || settings.bedtime
                    return on && !ReminderPlanner.isMoot(id, babies: babies, now: now)
                })
            let plan = ReminderPlanner.plan(
                settings: settings, preferences: preferences, showsNapPrediction: profile.showsNapPrediction,
                babies: babies, ledger: ledger, now: now, reservedSlots: keptSnoozes.count)
            wanted = plan.requests
            ledger = plan.ledger
        }

        let wantedIds = Set(wanted.map(\.id))
        let stale = pending.map(\.identifier).filter { !wantedIds.contains($0) && !keptSnoozes.contains($0) }
        if !stale.isEmpty { center.removePending(stale) }
        let content = ReminderContent(language: profile.language.code)
        let byId = Dictionary(pending.map { ($0.identifier, $0) }, uniquingKeysWith: { first, _ in first })
        for reminder in wanted {
            let request = Self.request(reminder, content: content)
            if let existing = byId[reminder.id], Self.same(existing, request) { continue }
            try? await center.add(request)
        }

        let moot = delivered.filter { ReminderPlanner.isMoot($0, babies: babies, now: now) }
        if !moot.isEmpty { center.removeDelivered(moot) }
        // Everything is off and its requests are gone: later saves can skip the center again.
        if !settings.anyOn { profile.defaults.set(false, forKey: Self.usedKey) }
    }

    #if DEBUG
    /// `-babytabs-reminder-demo nap|vitamind`: that reminder for the first baby 12 seconds out, for the
    /// screenshot capture (one per launch, so its banner can be expanded). `demo.` ids, so refreshes
    /// leave them alone.
    func scheduleDemo(_ kind: ReminderKind) async {
        guard await requestAuthorization(), let baby = (try? store.household())?.babies.first else { return }
        // The launch refresh skips the center with every reminder off, so the buttons come from here.
        registerCategories()
        let content = ReminderContent(language: profile.language.code)
        let window = PredictedTimeWindow(
            windowStart: store.now().addingTimeInterval(20 * 60),
            pointEstimate: store.now().addingTimeInterval(35 * 60),
            windowEnd: store.now().addingTimeInterval(50 * 60))
        let reminder = PlannedReminder(
            id: "demo.\(kind.rawValue)", kind: kind, babyId: baby.id, babyName: baby.name,
            fireDate: Date().addingTimeInterval(12), window: kind == .nap ? window : nil, multipleBabies: false)
        try? await center.add(Self.request(reminder, content: content))
    }
    #endif

    // MARK: Inputs

    /// Every baby, not just the one Today shows, with the same inputs Today's prediction uses.
    private func reminderBabies() -> [ReminderBaby] {
        guard let household = try? store.household() else { return [] }
        let now = store.now()
        let settings = profile.reminders
        let sleepOn =
            (settings.napHeadsUp || settings.bedtime) && TodayRules.tracks(household.preferences, .sleep)
            && profile.showsNapPrediction
        return household.babies.map { baby in
            let sleeps = (try? store.sleepIntervalsForPrediction(babyId: baby.id, asOf: now)) ?? []
            let prediction =
                sleepOn
                ? SleepPredictionEngine.predict(
                    birthDate: baby.birthDate, dueDate: baby.dueDate, sleeps: sleeps, now: now,
                    overrides: profile.planOverrides(for: baby.id, nightWindow: baby.nightWindow),
                    nightWindow: baby.nightWindow) : nil
            let dosed = (try? store.today(babyId: baby.id))?.vitaminD != nil
            return ReminderBaby(
                id: baby.id, name: baby.name, sleeps: sleeps, prediction: prediction, vitaminDLoggedToday: dosed)
        }
    }

    private var ledger: [String: ReminderLedgerEntry] {
        get {
            profile.defaults.data(forKey: Self.ledgerKey)
                .flatMap { try? JSONDecoder().decode([String: ReminderLedgerEntry].self, from: $0) } ?? [:]
        }
        set { profile.defaults.set(try? JSONEncoder().encode(newValue), forKey: Self.ledgerKey) }
    }

    // MARK: Requests

    private static func allows(_ status: UNAuthorizationStatus) -> Bool {
        status == .authorized || status == .provisional || status == .ephemeral
    }

    /// Gregorian in the app's zone (Stockholm, or the device's with "Follow device timezone"), read
    /// fresh so a switch applies without relaunch.
    private static var appCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = AppTimeZone.current
        return calendar
    }

    static func request(_ reminder: PlannedReminder, content builder: ReminderContent) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = builder.title(reminder.kind)
        content.body = builder.body(reminder)
        content.sound = .default
        content.interruptionLevel = .active
        content.threadIdentifier = reminder.babyId.uuidString
        content.categoryIdentifier = reminder.kind == .vitaminD ? vitaminDCategory : sleepCategory
        content.userInfo = [
            "babyId": reminder.babyId.uuidString, "kind": reminder.kind.rawValue,
            "fireAt": reminder.fireDate.timeIntervalSince1970,
        ]
        return UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger(reminder.fireDate))
    }

    private static func trigger(_ date: Date) -> UNCalendarNotificationTrigger {
        let components = appCalendar.dateComponents(
            [.timeZone, .year, .month, .day, .hour, .minute, .second], from: date)
        return UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
    }

    /// The lock-screen buttons, in the app's language: re-registered when it changes. They run in
    /// the background without unlocking, so they also work from a paired Watch.
    private func registerCategories() {
        let language = profile.language.code
        guard language != registeredLanguage else { return }
        registeredLanguage = language
        let content = ReminderContent(language: language)
        let action = { (id: String) in UNNotificationAction(identifier: id, title: content.action(id), options: []) }
        center.setCategories([
            UNNotificationCategory(
                identifier: Self.sleepCategory,
                actions: [action(ReminderAction.startSleepId), action(ReminderAction.snoozeId)],
                intentIdentifiers: []),
            UNNotificationCategory(
                identifier: Self.vitaminDCategory, actions: [action(ReminderAction.logVitaminDId)],
                intentIdentifiers: []),
        ])
    }

    static func fireDate(_ request: UNNotificationRequest) -> Date? {
        (request.content.userInfo["fireAt"] as? TimeInterval).map(Date.init(timeIntervalSince1970:))
    }

    private static func same(_ a: UNNotificationRequest, _ b: UNNotificationRequest) -> Bool {
        fireDate(a) == fireDate(b) && a.content.title == b.content.title && a.content.body == b.content.body
    }
}
