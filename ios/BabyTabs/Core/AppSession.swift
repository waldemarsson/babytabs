import BabyTabsCore
import Foundation
import OSLog
import Observation
import WidgetKit

/// Reloads Home Screen, Lock Screen and StandBy sleep widgets; replaced with a no-op in tests.
protocol WidgetTimelineReloader: AnyObject {
    func reloadSleepWidgets()
}

final class WidgetKitReloader: WidgetTimelineReloader {
    func reloadSleepWidgets() {
        WidgetCenter.shared.reloadTimelines(ofKind: SharedStorage.sleepWidgetKind)
    }
}

final class NoOpWidgetReloader: WidgetTimelineReloader {
    func reloadSleepWidgets() {}
}

/// A tap outside the app that opens Today on a baby (`AppSession.openBaby`).
struct OpenBabyRequest: Equatable {
    let babyId: UUID
    /// With a sleep running, its drawer opens too, Stop ready.
    let showsRunningSleep: Bool
}

/// Local root state machine backed by `LocalStore` and `LocalProfileStore`.
@Observable
final class AppSession {
    private(set) var screen = Screen.launching
    private(set) var household: Household?
    /// Bumped whenever synced changes land, a reminder button logged something or the app's time
    /// zone changed, so the visible screen reloads.
    private(set) var syncGeneration = 0
    /// Set by a tapped reminder, Live Activity or widget; Today selects that baby (`takeOpenBabyRequest`).
    private(set) var openBabyRequest: OpenBabyRequest?
    /// Set by a tapped baby monitor notification (`takeOpenMonitorRequest`).
    private(set) var openMonitorRequest = false
    /// The one sync start-up every caller waits for (`startSync`).
    @ObservationIgnored private var syncStart: Task<Void, Never>?

    @ObservationIgnored let store: LocalStore
    @ObservationIgnored let profile: LocalProfileStore
    /// `nil` when sync is disabled (`-babytabs-disable-sync`, unit tests).
    let sync: CloudSyncManager?
    /// `nil` without a notification center (most unit tests).
    let reminders: ReminderScheduler?
    /// The built-in sleep sounds (SWF-74); silent unless the app hands it a real audio backend.
    let noise: NoisePlayer
    /// The baby monitor (SWF-155); silent unless the app hands it a real audio backend.
    let monitor: BabyMonitor
    /// `nil` without an ActivityKit client (most unit tests).
    let liveActivities: SleepLiveActivityController?
    /// Reloads `SleepStatusWidget` timelines; no-op in unit tests unless a test passes a spy.
    let widgetReloader: any WidgetTimelineReloader

    var language: LanguageSetting { profile.language }
    var caregiverName: String? { profile.name }

    init(
        store: LocalStore, profile: LocalProfileStore, sync: CloudSyncManager? = nil,
        notifications: (any NotificationCenterClient)? = nil, noise: NoisePlayer? = nil,
        monitor: BabyMonitor? = nil,
        liveActivity: (any SleepLiveActivityClient)? = nil,
        widgetReloader: any WidgetTimelineReloader = NoOpWidgetReloader()
    ) {
        self.store = store
        self.profile = profile
        self.sync = sync
        let noise = noise ?? NoisePlayer(backend: SilentNoiseAudioBackend(), profile: profile)
        self.noise = noise
        self.monitor =
            monitor
            ?? BabyMonitor(
                network: BonjourMonitorNetwork(), audio: SilentMonitorAudioBackend(), notifications: notifications,
                noise: noise, profile: profile)
        self.widgetReloader = widgetReloader
        reminders = notifications.map { ReminderScheduler(center: $0, store: store, profile: profile) }
        liveActivities = liveActivity.map { SleepLiveActivityController(client: $0, store: store, profile: profile) }
        sync?.onRemoteChange = { [weak self] in self?.remoteChanged() }
        sync?.finishRemoteChange = { [weak self] in await self?.liveActivities?.settle() }
        store.observeLocalChanges { [weak self] _ in self?.inputsChanged() }
        profile.onReminderInputsChange = { [weak self] in self?.inputsChanged() }
        profile.language.onChange = { [weak self] in self?.inputsChanged() }
        AppTimeZone.followsDevice = profile.followsDeviceTimeZone
        profile.onTimeZoneChange = { [weak self] in self?.timeZoneChanged() }
        // Travelling with the switch on: the device's zone moved, so days and reminders move too.
        timeZoneObserver = NotificationCenter.default.addObserver(
            forName: .NSSystemTimeZoneDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.profile.followsDeviceTimeZone else { return }
                NSTimeZone.resetSystemTimeZone()
                self.timeZoneChanged()
            }
        }
    }

    @ObservationIgnored private var timeZoneObserver: (any NSObjectProtocol)?

    /// Reminders, sleep Live Activities, and sleep widgets follow every write, synced change,
    /// activation and settings change.
    private func inputsChanged() {
        reminders?.setNeedsRefresh()
        liveActivities?.setNeedsRefresh()
        widgetReloader.reloadSleepWidgets()
    }

    /// The "Follow device timezone" switch flipped, or the device's zone changed while it is on.
    private func timeZoneChanged() {
        AppTimeZone.followsDevice = profile.followsDeviceTimeZone
        syncGeneration += 1
        inputsChanged()
    }

    /// Launch routing: checks local profile and SwiftData household with zero network calls; sync
    /// starts after, without blocking it.
    /// Idempotent: launch calls it without a window (a silent push), and `RootView` again.
    func start() async {
        refreshRoute()
        inputsChanged()
        await startSync()
    }

    /// Launch and the window wait for the same start-up, so a second caller can't sync before the
    /// account check resolves (SWF-85 F1).
    private func startSync() async {
        guard let sync else { return }
        let task = syncStart ?? Task { await sync.start() }
        syncStart = task
        await task.value
    }

    /// Back in the foreground: sync catches up, and reminders follow the clock.
    func becameActive() async {
        inputsChanged()
        await monitor.becameActive()
        await sync?.resume()
    }

    /// Whether the active household was shared by another caregiver (vs. owned by this user).
    var isSharedHousehold: Bool {
        (try? store.activeHousehold())?.zoneScope == CloudScope.shared.rawValue
    }

    private func remoteChanged() {
        refreshRoute()
        syncGeneration += 1
        inputsChanged()
    }

    func refreshHousehold() {
        do {
            let loaded = try store.household()
            household = loaded
            // Only what the store really says ends a running monitor, never a failed read.
            monitor.householdChanged(loaded)
        } catch {
            household = nil
        }
    }

    /// The baby Today shows: the stored selection, else the newest (as `TodayStore` picks it). Ultra-Dim's
    /// schedule follows this baby's night window (SWF-114).
    var selectedBaby: Baby? {
        let babies = household?.babies ?? []
        let stored = profile.defaults.string(forKey: SharedStorage.selectedBabyKey).flatMap(UUID.init(uuidString:))
        return babies.first { $0.id == stored } ?? babies.last
    }

    private func refreshRoute() {
        refreshHousehold()
        screen = OnboardingRules.route(caregiverName: profile.name, household: household)
    }

    // MARK: - Reminders

    /// A reminder's button or body. A conflict (a sleep already running, today's dose logged) or a
    /// baby deleted since is a silent no-op.
    func handleReminder(_ action: ReminderAction) async {
        switch action {
        case .startSleep(let babyId): _ = try? await startSleep(babyId: babyId)
        case .logVitaminD(let babyId): _ = try? await logVitaminD(babyId: babyId)
        case .snooze(let content): await reminders?.snooze(content)
        case .open(let babyId): openBaby(babyId)
        case .openMonitor: openMonitorRequest = true
        }
        // Today reloads to show what the button logged.
        syncGeneration += 1
        // A button runs in the background: finish the reminder refresh its write started before
        // iOS can suspend the app (review L1).
        await reminders?.settle()
    }

    /// Turning a reminder on asks iOS first, once; refused (now or earlier), nothing changes, so the
    /// toggle stays off and Settings shows the denied row.
    func updateReminders(_ settings: ReminderSettings) async {
        let old = profile.reminders
        let turnsOn =
            (settings.napHeadsUp && !old.napHeadsUp) || (settings.bedtime && !old.bedtime)
            || (settings.vitaminD && !old.vitaminD)
        if turnsOn, let reminders, !(await reminders.requestAuthorization()) { return }
        profile.setReminders(settings)
    }

    /// A tapped reminder, or a Live Activity or sleep widget tapped outside its button
    /// (`babytabs://sleep/<baby id>`), which also shows the running sleep: Today selects that baby.
    func openBaby(_ babyId: UUID, showsRunningSleep: Bool = false) {
        profile.defaults.set(babyId.uuidString, forKey: TodayStore.selectedBabyKey)
        openBabyRequest = OpenBabyRequest(babyId: babyId, showsRunningSleep: showsRunningSleep)
        widgetReloader.reloadSleepWidgets()
    }

    // MARK: - Live Activities

    /// The Live Activity's Stop sleep button (SWF-73). A sleep already stopped or deleted (another
    /// caregiver got there first) still ends its activity.
    func stopSleepFromLiveActivity(eventId: String) async {
        do {
            _ = try await stopSleep(eventId: eventId)
        } catch .sleepGone, .sleepAlreadyStopped {
        } catch {
            SleepLiveActivityController.log.error("Stop sleep failed: \(String(describing: error))")
            widgetReloader.reloadSleepWidgets()
            return
        }
        if let id = UUID(uuidString: eventId) { await liveActivities?.end(eventId: id) }
        await finishOutsideWrite()
    }

    /// Start / Stop sleep on a Home Screen or StandBy widget (SWF-75). A Start with a sleep already
    /// running, or for a baby deleted since, changes nothing.
    func toggleSleepFromWidget(babyId: String, stopEventId: String?) async {
        if let stopEventId { return await stopSleepFromLiveActivity(eventId: stopEventId) }
        if let id = UUID(uuidString: babyId) { _ = try? await startSleep(babyId: id) }
        await finishOutsideWrite()
    }

    /// A button outside the app may have launched it in the background: every surface is up to date before
    /// iOS can suspend it. The widget reloads even when nothing changed, because it was showing something
    /// stale. It redraws only once this returns, so nothing here waits for iCloud: the upload holds
    /// background time of its own (`CloudSyncManager.localChanged`, or `start` on a cold launch).
    private func finishOutsideWrite() async {
        syncGeneration += 1
        widgetReloader.reloadSleepWidgets()
        await liveActivities?.settle()
        await reminders?.settle()
    }

    /// The baby a tap asked Today to show, once.
    func takeOpenBabyRequest() -> OpenBabyRequest? {
        defer { openBabyRequest = nil }
        return openBabyRequest
    }

    /// Whether a tapped monitor notification asked for the monitor, once.
    func takeOpenMonitorRequest() -> Bool {
        defer { openMonitorRequest = false }
        return openMonitorRequest
    }

    // MARK: - Profile & Onboarding

    func saveProfile(name: String, language code: String) async throws(FlowError) {
        profile.setName(name)
        profile.language.setLanguage(code)
        inputsChanged()
        do {
            if try store.household() == nil {
                _ = try store.createHousehold()
            }
        } catch {
            throw FlowError.general(error)
        }
        refreshRoute()
    }

    func updateAccount(name: String, language code: String) async throws(FlowError) {
        profile.setName(name)
        profile.language.setLanguage(code)
        inputsChanged()
    }

    func addBaby(_ baby: NewBaby) async throws(FlowError) {
        do {
            if try store.household() == nil {
                _ = try store.createHousehold()
            }
            _ = try store.addBaby(
                name: baby.name, birthDate: baby.birthDate, dueDate: baby.dueDate, avatarColor: baby.avatarColor)
        } catch {
            throw FlowError.addBaby(error)
        }
        refreshRoute()
        widgetReloader.reloadSleepWidgets()
    }

    // MARK: - Backup Import

    func previewBackup(_ document: BackupDocument) throws -> BackupPreview {
        try BackupImporter(store: store).preview(document)
    }

    /// Imports the NAS backup, then leaves onboarding if it was open and reloads the visible screen.
    @discardableResult
    func importBackup(_ document: BackupDocument) throws -> BackupPreview {
        let preview = try BackupImporter(store: store).importBackup(document)
        refreshRoute()
        syncGeneration += 1
        widgetReloader.reloadSleepWidgets()
        return preview
    }

    // MARK: - Household & Babies

    func loadHousehold() async throws(FlowError) -> Household {
        let loaded: Household?
        do {
            loaded = try store.household()
        } catch {
            throw FlowError.general(error)
        }
        guard let loaded else {
            refreshRoute()
            throw .failed
        }
        household = loaded
        return loaded
    }

    func savePreferences(_ preferences: HouseholdPreferences) async throws(FlowError) -> Household {
        do {
            let updated = try store.updatePreferences(preferences)
            household = updated
            inputsChanged()
            return updated
        } catch {
            throw FlowError.general(error)
        }
    }

    func deleteHousehold() async throws(FlowError) {
        do {
            try store.deleteHousehold()
        } catch {
            throw FlowError.general(error)
        }
        noise.stop()
        refreshRoute()
        inputsChanged()
    }

    /// Leaves a household another caregiver shared; their data is untouched.
    func leaveSharedHousehold() {
        noise.stop()
        sync?.leaveSharedHousehold()
        refreshRoute()
        inputsChanged()
    }

    func baby(id: UUID) async throws(FlowError) -> Baby {
        do {
            return try store.baby(id: id)
        } catch {
            throw FlowError.general(error)
        }
    }

    func addSettingsBaby(_ baby: NewBaby) async throws(FlowError) {
        do {
            _ = try store.addBaby(
                name: baby.name, birthDate: baby.birthDate, dueDate: baby.dueDate, avatarColor: baby.avatarColor,
                nightWindow: baby.nightWindow)
            refreshHousehold()
            widgetReloader.reloadSleepWidgets()
        } catch {
            throw FlowError.addBaby(error)
        }
    }

    func updateBaby(id: UUID, _ baby: NewBaby) async throws(FlowError) {
        do {
            _ = try store.updateBaby(
                id: id, name: baby.name, birthDate: baby.birthDate, dueDate: baby.dueDate,
                avatarColor: baby.avatarColor,
                nightWindow: baby.nightWindow)
            refreshHousehold()
            // The night window feeds reminders and Live Activities too, not just the widget.
            inputsChanged()
        } catch {
            throw FlowError.addBaby(error)
        }
    }

    /// Removing the last baby re-routes to "Add your baby".
    func removeBaby(id: UUID) async throws(FlowError) {
        do {
            try store.removeBaby(id: id)
        } catch {
            throw FlowError.general(error)
        }
        refreshRoute()
        inputsChanged()
    }

    // MARK: - Today

    /// The baby's day going on now. `predicted`: `predictSleep`'s state.
    func currentDay(babyId: UUID, now: Date, predicted: SleepPredictionState?) throws(FlowError) -> BabyDay {
        do {
            return try store.babyDays(babyId: babyId, now: now, predicted: predicted).current
        } catch {
            throw FlowError.general(error)
        }
    }

    /// A past day by its date.
    func pastDay(babyId: UUID, date: String, now: Date, predicted: SleepPredictionState?) throws(FlowError) -> BabyDay {
        do {
            guard let day = try store.babyDays(babyId: babyId, date: date, now: now, predicted: predicted).day(date)
            else { throw LocalStoreError.validation(field: "date", message: "date must be a valid YYYY-MM-DD date.") }
            return day
        } catch {
            throw FlowError.general(error)
        }
    }

    /// One of the baby's days, with the vitamin D dose of the calendar's `vitaminDDate`.
    func loadDay(babyId: UUID, day: BabyDay, vitaminDDate: String) async throws(FlowError)
        -> (TodayResponse, [EventResponse])
    {
        do {
            let today = try store.today(babyId: babyId, date: vitaminDDate, day: day)
            let events = try store.events(babyId: babyId, day: day)
            return (today, events)
        } catch {
            throw FlowError.general(error)
        }
    }

    /// Whether the baby has any timeline event, whatever its day.
    func hasLoggedEvents(babyId: UUID) throws(FlowError) -> Bool {
        do {
            return try store.hasTimelineEvents(babyId: babyId)
        } catch {
            throw FlowError.general(error)
        }
    }

    /// The events that start on the calendar's `date`.
    func loadEvents(babyId: UUID, date: String) async throws(FlowError) -> [EventResponse] {
        do {
            return try store.events(babyId: babyId, date: date)
        } catch {
            throw FlowError.general(error)
        }
    }

    // MARK: - Sleep, Bottle, Diaper, Vitamin D

    func startSleep(babyId: UUID, startTime: Date? = nil) async throws(FlowError) -> EventResponse {
        do {
            return try store.startSleep(babyId: babyId, startTime: startTime)
        } catch {
            throw FlowError.startSleep(error)
        }
    }

    /// The baby's running sleep, whichever baby Today shows.
    func runningSleep(babyId: UUID) -> SleepSummary? {
        guard let sleep = try? store.today(babyId: babyId).lastSleep, sleep.isActive else { return nil }
        return sleep
    }

    func logCompletedSleep(babyId: UUID, startTime: Date, endTime: Date, notes: String?, kind: SleepKind? = nil)
        async throws(FlowError) -> EventResponse
    {
        do {
            return try store.logCompletedSleep(
                babyId: babyId, startTime: startTime, endTime: endTime, notes: notes, kind: kind)
        } catch {
            throw FlowError.logCompletedSleep(error)
        }
    }

    func stopSleep(eventId: String) async throws(FlowError) -> EventResponse {
        guard let uuid = UUID(uuidString: eventId) else { throw .sleepGone }
        let stopped: EventResponse
        do {
            stopped = try store.stopSleep(eventId: uuid)
        } catch {
            throw FlowError.stopSleep(error)
        }
        // Only a stop on this iPhone: another caregiver's synced edit never cuts the sound.
        noise.sleepStopped()
        return stopped
    }

    func editSleepStart(eventId: String, startTime: Date) async throws(FlowError) -> EventResponse {
        guard let uuid = UUID(uuidString: eventId) else { throw .sleepGone }
        do {
            return try store.editEvent(eventId: uuid, patch: EventEditPatch(startTime: startTime))
        } catch {
            throw FlowError.editSleepStart(error)
        }
    }

    func editSleepNote(eventId: String, notes: String) async throws(FlowError) -> EventResponse {
        guard let uuid = UUID(uuidString: eventId) else { throw .sleepGone }
        do {
            return try store.editEvent(eventId: uuid, patch: EventEditPatch(notes: notes))
        } catch {
            // Same failures as a start edit: gone, or a general error.
            throw FlowError.editSleepStart(error)
        }
    }

    /// `at`: a picked time; `nil` is the moment of saving.
    func logBottle(babyId: UUID, amountMl: Int, at: Date? = nil) async throws(FlowError) -> EventResponse {
        do {
            return try store.logBottle(babyId: babyId, amountMl: amountMl, fedAt: at)
        } catch {
            throw FlowError.logBottle(error)
        }
    }

    func logDiaper(babyId: UUID, _ option: DiaperOption, notes: String?, at: Date? = nil) async throws(FlowError)
        -> EventResponse
    {
        let req = DiaperRequest(option: option, notes: notes)
        do {
            return try store.logDiaper(
                babyId: babyId, pee: req.pee, poop: req.poop, size: req.size, changedAt: at, notes: req.notes)
        } catch {
            throw FlowError.general(error)
        }
    }

    func logVitaminD(babyId: UUID) async throws(FlowError) -> EventResponse {
        do {
            return try store.logVitaminD(babyId: babyId)
        } catch {
            throw FlowError.logVitaminD(error)
        }
    }

    // MARK: - Breastfeed

    func breastRecommendation(babyId: UUID) async throws(FlowError) -> BreastSuggestion? {
        do {
            return try store.breastRecommendation(babyId: babyId)
        } catch {
            throw FlowError.general(error)
        }
    }

    func startBreastfeed(babyId: UUID, side: BreastSide) async throws(FlowError) -> BreastSession {
        do {
            return try store.startBreast(babyId: babyId, side: side)
        } catch {
            throw FlowError.startBreastfeed(error)
        }
    }

    func breastfeedAction(_ action: BreastfeedAction, eventId: String) async throws(FlowError) -> BreastSession {
        guard let uuid = UUID(uuidString: eventId) else { throw .breastfeedGone }
        do {
            return switch action {
            case .switch: try store.switchBreast(eventId: uuid)
            case .pause: try store.pauseBreast(eventId: uuid)
            case .resume(let side): try store.resumeBreast(eventId: uuid, side: side)
            }
        } catch {
            throw FlowError.breastfeedAction(error)
        }
    }

    func finishBreastfeed(eventId: String) async throws(FlowError) -> EventResponse {
        guard let uuid = UUID(uuidString: eventId) else { throw .breastfeedGone }
        do {
            return try store.finishBreast(eventId: uuid)
        } catch {
            throw FlowError.finishBreastfeed(error)
        }
    }

    // MARK: - Edit & Delete Event

    func editEvent(eventId: String, _ edit: EventEdit) async throws(FlowError) -> EventResponse {
        guard let uuid = UUID(uuidString: eventId) else { throw .eventGone }
        do {
            return try store.editEvent(eventId: uuid, patch: edit.patch)
        } catch {
            throw FlowError.editEvent(error)
        }
    }

    /// Already gone counts as deleted.
    func deleteEvent(eventId: String) async throws(FlowError) {
        guard let uuid = UUID(uuidString: eventId) else { return }
        do {
            try store.deleteEvent(eventId: uuid)
        } catch LocalStoreError.notFound {
            return
        } catch {
            throw FlowError.deleteEvent(error)
        }
    }

    // MARK: - Charts & Weights

    func weights(babyId: UUID) async throws(FlowError) -> [Weight] {
        do {
            return try store.weights(babyId: babyId)
        } catch {
            throw FlowError.general(error)
        }
    }

    func logWeight(babyId: UUID, measuredOn: String, grams: Int, notes: String? = nil) async throws(FlowError) -> Weight
    {
        do {
            return try store.logWeight(babyId: babyId, measuredOn: measuredOn, grams: grams, notes: notes)
        } catch {
            throw FlowError.logWeight(error)
        }
    }

    func editWeight(eventId: String, measuredOn: String?, grams: Int?, notes: String?) async throws(FlowError) -> Weight
    {
        guard let uuid = UUID(uuidString: eventId) else { throw .eventGone }
        do {
            return try store.editWeight(eventId: uuid, measuredOn: measuredOn, grams: grams, notes: notes)
        } catch {
            throw FlowError.editWeight(error)
        }
    }

    func deleteWeight(eventId: String) async throws(FlowError) {
        guard let uuid = UUID(uuidString: eventId) else { return }
        do {
            try store.deleteWeight(eventId: uuid)
        } catch LocalStoreError.notFound {
            return
        } catch {
            throw FlowError.deleteEvent(error)
        }
    }

    /// The finished breastfeeds of the baby's last `days` days, for Trends.
    func finishedBreastfeeds(babyId: UUID, days: Int, now: Date) async throws(FlowError) -> [FinishedBreastfeed] {
        do {
            let since = try AppTimeZone.addDays(-days, to: AppTimeZone.appDateString(at: now))
            return try store.finishedBreastfeeds(babyId: babyId, since: since)
        } catch {
            throw FlowError.general(error)
        }
    }

    /// The baby's last `days` days up to the current one, for Trends.
    func babyDays(baby: Baby, days: Int, now: Date) async throws(FlowError) -> BabyDays {
        // Only an unmarked running sleep needs the prediction to know its day.
        let running = runningSleep(babyId: baby.id)
        let predicted = running == nil ? nil : await predictSleep(baby: baby, at: now)?.result.state
        do {
            let since = try AppTimeZone.addDays(-days, to: AppTimeZone.appDateString(at: now))
            return try store.babyDays(babyId: baby.id, date: since, throughNow: true, now: now, predicted: predicted)
        } catch {
            throw FlowError.general(error)
        }
    }

    /// A nap prediction with what it was made from.
    struct PredictedSleep {
        let result: SleepPrediction
        let sleeps: [SleepInterval]
        let overrides: SleepPlanOverrides
    }

    /// nil while sleep isn't tracked or the prediction is off on this iPhone; a read failure just hides
    /// it.
    func predictSleep(baby: Baby, at now: Date) async -> PredictedSleep? {
        guard TodayRules.tracks(household?.preferences, .sleep), profile.showsNapPrediction,
            let sleeps = try? await sleepIntervalsForPrediction(babyId: baby.id, asOf: now)
        else { return nil }
        let overrides = profile.planOverrides(for: baby.id, nightWindow: baby.nightWindow)
        return PredictedSleep(
            result: SleepPredictionEngine.predict(
                birthDate: baby.birthDate, dueDate: baby.dueDate, sleeps: sleeps, now: now, overrides: overrides,
                nightWindow: baby.nightWindow),
            sleeps: sleeps, overrides: overrides)
    }

    func sleepIntervalsForPrediction(babyId: UUID, asOf: Date) async throws(FlowError) -> [SleepInterval] {
        do {
            return try store.sleepIntervalsForPrediction(babyId: babyId, asOf: asOf)
        } catch {
            throw FlowError.general(error)
        }
    }

    // MARK: - Development Leaps

    func leapMarks(babyId: UUID) async throws(FlowError) -> [LeapMarkRecord] {
        do {
            return try store.leapMarks(babyId: babyId)
        } catch {
            throw FlowError.general(error)
        }
    }

    func setLeapMark(babyId: UUID, leapNumber: Int, mark: LeapMark) async throws(FlowError) {
        do {
            _ = try store.setLeapMark(babyId: babyId, leapNumber: leapNumber, mark: mark)
        } catch {
            throw FlowError.general(error)
        }
    }

    func clearLeapMark(babyId: UUID, leapNumber: Int) async throws(FlowError) {
        do {
            _ = try store.clearLeapMark(babyId: babyId, leapNumber: leapNumber)
        } catch {
            throw FlowError.general(error)
        }
    }
}
