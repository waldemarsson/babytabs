import BabyTabsCore
import Foundation
import Observation

/// The Today screen's state: which baby and calendar day are shown, and that day's view-model.
@Observable
final class TodayStore {
    enum Content: Equatable {
        case loading
        case loaded(TodayViewModel)
        case failed(FlowError)
    }

    static let selectedBabyKey = SharedStorage.selectedBabyKey
    /// A resume refetches only when the last fetch is older than this (the PWA's `RESUME_REFRESH_STALE_MS`).
    static let staleAfter: TimeInterval = 30

    private(set) var babies: [Baby] = []
    private(set) var selectedBabyId: UUID?
    private(set) var preferences: HouseholdPreferences?
    private(set) var selectedDate: String
    /// On today, that day is re-resolved at every refresh; on a past day the date stays put.
    private(set) var followsToday = true
    private(set) var content = Content.loading
    /// The tile whose one-tap action is running.
    private(set) var pendingTile: TileAction?
    /// Each finished sleep start or stop from Today, for its haptic: success, or the failure.
    private(set) var sleepWrite = SleepWrite(count: 0, failed: false)

    struct SleepWrite: Equatable {
        var count: Int
        var failed: Bool
    }
    /// The last tile action's failure, shown under the grid.
    private(set) var tileError: FlowError?
    /// Yesterday had logged events without a Vitamin D dose, and today's dose is still untaken.
    private(set) var missedVitaminDYesterday = false
    /// Whether the selected baby has any timeline event, whatever its day.
    private(set) var hasLoggedEvents = true

    enum TileAction: Equatable { case sleep, vitaminD }

    /// What the prediction says a running sleep is, also on a past day it reaches into.
    private(set) var predictedState: SleepPredictionState?
    /// The selected baby's nap prediction; only on today, while sleep is tracked and the prediction
    /// is switched on on this iPhone.
    private(set) var sleepPrediction: SleepPrediction?
    /// The selected baby's nap count and target bedtime on this iPhone (SWF-72).
    private(set) var planOverrides = SleepPlanOverrides.auto
    /// The sleeps `sleepPrediction` was built from, for the Sleep plan's strip and previews.
    private(set) var predictionSleeps: [SleepInterval] = []

    /// The selected day's events as served, for the edit sheets (notes, segments).
    private(set) var dayEvents: [EventResponse] = []
    /// The row whose long-press Delete is running.
    private(set) var deletingEventId: String?
    /// The last long-press Delete's failure, shown above the timeline.
    private(set) var deleteError: FlowError?

    @ObservationIgnored let session: AppSession
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let clock: @Sendable () -> Date

    /// `defaults` is the session profile's (the App Group suite) unless a test passes its own.
    init(session: AppSession, defaults: UserDefaults? = nil, clock: @escaping @Sendable () -> Date = Date.init) {
        self.session = session
        self.defaults = defaults ?? session.profile.defaults
        self.clock = clock
        selectedDate = AppTimeZone.appDateString(at: clock())
    }

    var selectedBaby: Baby? { babies.first { $0.id == selectedBabyId } }
    /// The selected baby's night (SWF-114): every night/nap call on Today reads it.
    var nightWindow: NightWindow { selectedBaby?.nightWindow ?? .default }

    /// The first load, and "Try again": the household must load, and a failure shows its error.
    func start() async {
        await load(household: .required, quiet: false)
    }

    /// Pull to refresh and resume: re-reads the household (the other caregiver may have changed
    /// the babies or what is tracked) and the day. A failure keeps what is on screen.
    func refresh() async {
        await load(household: .optional, quiet: true)
    }

    func refreshIfStale() async {
        guard let lastFetchedAt, clock().timeIntervalSince(lastFetchedAt) > Self.staleAfter else { return }
        await refresh()
    }

    /// Today's 1 Hz tick: once the clock passes the moment the prediction's answer changes on its
    /// own (`refreshAt`), re-runs only the prediction, once per boundary (SWF-71).
    func recomputePredictionIfDue() async {
        let now = clock()
        guard let due = sleepPrediction?.refreshAt, now > due, due != lastRecomputeBoundary,
            let baby = selectedBaby
        else { return }
        // Only once per boundary: a re-run that lands on the same boundary must not loop.
        lastRecomputeBoundary = due
        let mine = generation
        let prediction = await session.predictSleep(baby: baby, at: now)
        guard mine == generation else { return }
        apply(prediction)
    }

    /// Today's 1 Hz tick: reloads once the calendar day has changed (or the time zone moved it), never on a
    /// past day.
    func refreshIfDayChanged() async {
        guard followsToday, case .loaded(let model) = content, BabyDay(containing: clock()) != model.day else { return }
        await load(household: .skip, quiet: true)
    }

    /// Stores the preference for the selected baby and re-runs only the prediction.
    func setPlanOverrides(_ overrides: SleepPlanOverrides) async {
        guard let baby = selectedBaby else { return }
        session.profile.setPlanOverrides(overrides, for: baby.id)
        let mine = generation
        let prediction = await session.predictSleep(baby: baby, at: clock())
        guard mine == generation else { return }
        apply(prediction)
    }

    /// The naps Auto plans today, also while another number is picked; nil at night. Predicted at most
    /// once per prediction: the sheet asks on every redraw.
    var autoNapCount: Int? {
        guard let current = sleepPrediction, let baby = selectedBaby else { return nil }
        guard planOverrides.napCount != nil else { return current.plannedNapsToday }
        if let cached = autoNapCountCache, cached.revision == sleepsRevision { return cached.count }
        autoNapCountComputations += 1
        let auto = SleepPredictionEngine.predict(
            birthDate: baby.birthDate, dueDate: baby.dueDate, sleeps: predictionSleeps, now: current.generatedAt,
            overrides: SleepPlanOverrides(bedtimeMinute: planOverrides.bedtimeMinute), nightWindow: baby.nightWindow)
        autoNapCountCache = (sleepsRevision, auto.plannedNapsToday)
        return auto.plannedNapsToday
    }

    @ObservationIgnored private var autoNapCountCache: (revision: Int, count: Int?)?
    /// How many times Auto was actually predicted, for the cache tests.
    @ObservationIgnored private(set) var autoNapCountComputations = 0

    /// What-if: the rest of today if the running nap ended `offsetMinutes` from now; logs nothing.
    func whatIf(offsetMinutes: Int) -> SleepWhatIf? {
        guard let current = sleepPrediction, let baby = selectedBaby else { return nil }
        return SleepWhatIf.preview(
            birthDate: baby.birthDate, dueDate: baby.dueDate, sleeps: predictionSleeps, current: current,
            now: clock(), offsetMinutes: offsetMinutes, overrides: planOverrides, nightWindow: baby.nightWindow)
    }

    func showPreviousDay() async {
        guard let previous = try? AppTimeZone.previousDateString(selectedDate) else { return }
        followsToday = false
        selectedDate = previous
        await load(household: .skip, quiet: false)
    }

    func showNextDay() async {
        guard !followsToday, let next = try? AppTimeZone.nextDateString(selectedDate) else { return }
        // `load` follows today again once this reaches it.
        selectedDate = next
        await load(household: .skip, quiet: false)
    }

    /// The calendar's pick (`YYYY-MM-DD`), clamped to the baby's birth date…today, which is followed again.
    func showDate(_ date: String) async {
        selectedDate = max(date, selectedBaby?.birthDate ?? date)
        followsToday = false
        await load(household: .skip, quiet: false)
    }

    /// Back to today from a past day, so a log from the quick-action bar shows its row.
    func showToday() async {
        guard !followsToday else { return }
        followsToday = true
        await load(household: .skip, quiet: false)
    }

    /// Keeps the selected day; the choice is remembered across launches.
    func selectBaby(_ id: UUID) async {
        guard id != selectedBabyId, babies.contains(where: { $0.id == id }) else { return }
        selectedBabyId = id
        defaults.set(id.uuidString, forKey: Self.selectedBabyKey)
        session.widgetReloader.reloadSleepWidgets()
        await load(household: .skip, quiet: false)
    }

    /// The Sleep tile: starts a sleep, or stops the running one, in place (PWA `handleSleepAction`).
    /// Today refreshes either way, so a conflict with another device shows the real state.
    func toggleSleep() async {
        guard pendingTile == nil, let baby = selectedBaby, case .loaded(let model) = content else { return }
        await tileAction(.sleep) { session throws(FlowError) in
            if let id = model.runningSleepId {
                _ = try await session.stopSleep(eventId: id)
            } else {
                _ = try await session.startSleep(babyId: baby.id)
            }
        }
    }

    /// The Sleep button's `Started 10m ago`: a sleep that began `minutesAgo` before now.
    func startSleep(minutesAgo: Int) async {
        guard pendingTile == nil, let baby = selectedBaby else { return }
        let start = clock().addingTimeInterval(-Double(minutesAgo) * 60)
        await tileAction(.sleep) { session throws(FlowError) in
            _ = try await session.startSleep(babyId: baby.id, startTime: start)
        }
    }

    /// The Vitamin D tile's one tap. A dose already logged elsewhere just refreshes to it.
    func logVitaminD() async {
        guard pendingTile == nil, let baby = selectedBaby else { return }
        await tileAction(.vitaminD) { session throws(FlowError) in
            _ = try await session.logVitaminD(babyId: baby.id)
        }
    }

    /// Hands a session started on Feed to the running screen (PWA `stashStartedSession`).
    /// Cleared on read, so a later visit reads the server rather than replaying a session that may
    /// have been finished elsewhere since.
    func stashStartedBreastSession(_ session: BreastSession) {
        startedBreastSession = session
    }

    func takeStartedBreastSession() -> BreastSession? {
        defer { startedBreastSession = nil }
        return startedBreastSession
    }

    func event(id: String) -> EventResponse? {
        dayEvents.first { $0.id == id }
    }

    /// A timeline row's long-press Delete, after its confirmation. Already gone counts as deleted.
    func deleteEvent(id: String) async {
        guard deletingEventId == nil else { return }
        deletingEventId = id
        deleteError = nil
        do throws(FlowError) {
            try await session.deleteEvent(eventId: id)
            tileError = nil
        } catch {
            deleteError = error.message == nil ? nil : error
        }
        await refresh()
        deletingEventId = nil
    }

    /// A successful write from another screen makes the last tile failure stale.
    func clearTileError() {
        tileError = nil
    }

    private func tileAction(_ action: TileAction, _ write: (AppSession) async throws(FlowError) -> Void) async {
        pendingTile = action
        tileError = nil
        var failed = false
        do throws(FlowError) {
            try await write(session)
        } catch {
            tileError = error.message == nil ? nil : error
            failed = true
        }
        if action == .sleep { sleepWrite = SleepWrite(count: sleepWrite.count + 1, failed: failed) }
        await refresh()
        pendingTile = nil
    }

    // MARK: Development card

    /// What the card needs beyond the household: the due date (only `GET /babies/{id}` carries it)
    /// and the leap marks, for the baby they were read for, with what was dismissed on this iPhone.
    struct DevelopmentInputs: Equatable {
        let babyId: UUID
        let dueDate: String?
        let marks: [Int: LeapMark]
        var dismissal: DevelopmentDismissal?
    }

    private(set) var development: DevelopmentInputs?

    /// The age in the header opens Development, and the line may show.
    var tracksDevelopment: Bool { preferences?.trackDevelopment == true }

    /// Reads the selected baby's due date and marks, only while development is tracked. Failures
    /// are silent: leaps are a secondary surface, and the card then counts from the birth date.
    func loadDevelopment() async {
        guard let baby = selectedBaby, tracksDevelopment else { return }
        let dueDate = (try? await session.baby(id: baby.id))?.dueDate
        let records = (try? await session.leapMarks(babyId: baby.id)) ?? []
        guard selectedBabyId == baby.id else { return }
        development = DevelopmentInputs(
            babyId: baby.id,
            dueDate: dueDate,
            marks: Dictionary(records.map { ($0.leapNumber, $0.mark) }) { _, last in last },
            dismissal: session.profile.developmentDismissal(for: baby.id)
        )
    }

    /// The card as Today's line shows it: nil once dismissed (SWF-189). Also nil until the due date is read,
    /// as counting from the birth date can give another week's note, which would flash past a dismissal.
    func developmentLine(today: String) -> DevelopmentCardContent? {
        guard let development, development.babyId == selectedBabyId, let card = developmentCard(today: today),
            development.dismissal?.hides(card) != true
        else { return nil }
        return card
    }

    /// Hides `card`, the one on the line, for the selected baby on this iPhone.
    func dismissDevelopment(_ card: DevelopmentCardContent) {
        guard let development, development.babyId == selectedBabyId else { return }
        let dismissal = DevelopmentDismissal(card, after: development.dismissal)
        session.profile.setDevelopmentDismissal(dismissal, for: development.babyId)
        self.development?.dismissal = dismissal
    }

    /// Today's development card for the selected baby on `today` (Stockholm), nil when tracking is
    /// off or there is nothing to show. Inputs read for another baby are ignored.
    /// Memoized: Today's body re-evaluates far more often than these inputs change, and building
    /// the card walks every leap and note.
    func developmentCard(today: String) -> DevelopmentCardContent? {
        guard let baby = selectedBaby else { return nil }
        let inputs = development?.babyId == baby.id ? development : nil
        let key = DevelopmentCardKey(
            babyId: baby.id, birthDate: baby.birthDate, dueDate: inputs?.dueDate, marks: inputs?.marks ?? [:],
            today: today, trackDevelopment: tracksDevelopment)
        if let cached = developmentCardCache, cached.key == key { return cached.card }
        developmentCardComputations += 1
        let card = DevelopmentCardContent(
            birthDate: key.birthDate, dueDate: key.dueDate, marks: key.marks,
            today: key.today, trackDevelopment: key.trackDevelopment
        )
        developmentCardCache = (key, card)
        return card
    }

    private struct DevelopmentCardKey: Equatable {
        let babyId: UUID
        let birthDate: String
        let dueDate: String?
        let marks: [Int: LeapMark]
        let today: String
        let trackDevelopment: Bool
    }

    @ObservationIgnored private var developmentCardCache: (key: DevelopmentCardKey, card: DevelopmentCardContent?)?
    /// How many times the card was actually built, for the cache tests.
    @ObservationIgnored private(set) var developmentCardComputations = 0

    /// The Sleep plan strip for `plan` at `now`. Memoized per plan and clock minute: the sheet
    /// redraws far more often than that.
    func sleepPlanStrip(_ plan: SleepPrediction, now: Date, zone: TimeZone = AppTimeZone.current) -> SleepPlanStrip {
        let inputs = SleepPlanStripInputs(
            plan: plan, sleepsRevision: sleepsRevision, nightWindow: nightWindow,
            minute: Int((now.timeIntervalSinceReferenceDate / 60).rounded(.down)), zone: zone.identifier)
        if let cached = sleepPlanStripCache, cached.inputs == inputs { return cached.strip }
        sleepPlanStripComputations += 1
        let strip = SleepPlanStrip(
            sleeps: predictionSleeps, prediction: plan, now: now, nightWindow: nightWindow, zone: zone)
        sleepPlanStripCache = (inputs, strip)
        return strip
    }

    private struct SleepPlanStripInputs: Equatable {
        let plan: SleepPrediction
        let sleepsRevision: Int
        let nightWindow: NightWindow
        let minute: Int
        let zone: String
    }

    @ObservationIgnored private var sleepPlanStripCache: (inputs: SleepPlanStripInputs, strip: SleepPlanStrip)?
    /// Bumped with every new prediction and its sleeps, so the caches never compare 60 days of sleeps.
    @ObservationIgnored private var sleepsRevision = 0
    /// How many times a strip was actually built, for the cache tests.
    @ObservationIgnored private(set) var sleepPlanStripComputations = 0

    // MARK: Loading

    private enum HouseholdRead { case required, optional, skip }

    @ObservationIgnored private(set) var startedBreastSession: BreastSession?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var lastFetchedAt: Date?
    @ObservationIgnored private var lastRecomputeBoundary: Date?

    /// Only the newest call applies its result: a day or baby switch made while an older request is
    /// in flight wins, so two days' data never mix.
    private func load(household: HouseholdRead, quiet: Bool, retryingMissingBaby: Bool = true) async {
        generation += 1
        let mine = generation
        if !quiet { content = .loading }
        do throws(FlowError) {
            switch household {
            case .required: try await readHousehold()
            case .optional: try? await readHousehold()
            case .skip: break
            }
            guard mine == generation, let baby = selectedBaby else { return }
            let fetchedAt = clock()
            // On every load, so any change to the sleeps, the baby or the plan moves it.
            let prediction = await session.predictSleep(baby: baby, at: fetchedAt)
            guard mine == generation else { return }
            let current = BabyDay(containing: fetchedAt)
            if selectedDate >= current.date { followsToday = true }
            if followsToday { selectedDate = current.date }
            let (day, today, events) = try await session.loadDay(babyId: baby.id, date: selectedDate)
            let hasLogged = events.isEmpty ? try session.hasLoggedEvents(babyId: baby.id) : true
            guard mine == generation else { return }
            let viewModel = TodayRules.buildTodayViewModel(today: today, events: events, fetchedAt: fetchedAt, day: day)
            if followsToday, let yesterday = try? AppTimeZone.previousDateString(day.date) {
                let yesterdayRaw = (try? await session.loadEvents(babyId: baby.id, date: yesterday)) ?? []
                let yesterdayTimeline = yesterdayRaw.map(TodayRules.timelineEvent)
                missedVitaminDYesterday = TodayRules.missedVitaminDYesterday(
                    viewModel.vitaminD,
                    yesterdayEvents: yesterdayTimeline,
                    yesterdayDate: yesterday,
                    preferences: preferences
                )
            } else {
                missedVitaminDYesterday = false
            }
            guard mine == generation else { return }
            apply(prediction)
            content = .loaded(viewModel)
            dayEvents = events
            hasLoggedEvents = hasLogged
            lastFetchedAt = fetchedAt
        } catch {
            guard mine == generation, error.message != nil else { return }
            if quiet, case .loaded = content { return }
            content = .failed(error)
        }
    }

    /// A past day shows no prediction.
    private func apply(_ prediction: AppSession.PredictedSleep?) {
        predictedState = prediction?.result.state
        let prediction = followsToday ? prediction : nil
        sleepPrediction = prediction?.result
        predictionSleeps = prediction?.sleeps ?? []
        sleepsRevision += 1
        planOverrides = prediction?.overrides ?? .auto
    }

    private func readHousehold() async throws(FlowError) {
        let household = try await session.loadHousehold()
        babies = household.babies
        preferences = household.preferences
        let stored = selectedBabyId ?? defaults.string(forKey: Self.selectedBabyKey).flatMap(UUID.init(uuidString:))
        // The newest baby by default, like the PWA's `requireOnboardedBaby`.
        selectedBabyId = babies.contains { $0.id == stored } ? stored : babies.last?.id
    }
}
