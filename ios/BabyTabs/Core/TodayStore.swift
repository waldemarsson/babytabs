import Foundation
import Observation

/// The Today screen's state: which baby and Stockholm day are shown, and that day's view-model.
@Observable
final class TodayStore {
    enum Content: Equatable {
        case loading
        case loaded(TodayViewModel)
        case failed(FlowError)
    }

    static let selectedBabyKey = "babytabs-selected-baby"
    /// A resume refetches only when the last fetch is older than this (the PWA's `RESUME_REFRESH_STALE_MS`).
    static let staleAfter: TimeInterval = 30

    private(set) var babies: [Baby] = []
    private(set) var selectedBabyId: UUID?
    private(set) var preferences: HouseholdPreferences?
    private(set) var selectedDate: String
    /// On today, "today" is re-resolved at every refresh; on a past day the date stays put.
    private(set) var followsToday = true
    private(set) var content = Content.loading

    @ObservationIgnored private let session: AppSession
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let clock: @Sendable () -> Date

    init(session: AppSession, defaults: UserDefaults = .standard, clock: @escaping @Sendable () -> Date = Date.init) {
        self.session = session
        self.defaults = defaults
        self.clock = clock
        selectedDate = AppTimeZone.appDateString(at: clock())
    }

    var selectedBaby: Baby? { babies.first { $0.id == selectedBabyId } }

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

    func showPreviousDay() async {
        guard let previous = try? AppTimeZone.previousDateString(selectedDate) else { return }
        followsToday = false
        selectedDate = previous
        await load(household: .skip, quiet: false)
    }

    func showNextDay() async {
        guard !followsToday, let next = try? AppTimeZone.nextDateString(selectedDate) else { return }
        if next >= AppTimeZone.appDateString(at: clock()) {
            followsToday = true
        }
        selectedDate = next
        await load(household: .skip, quiet: false)
    }

    /// Keeps the selected day; the choice is remembered across launches.
    func selectBaby(_ id: UUID) async {
        guard id != selectedBabyId, babies.contains(where: { $0.id == id }) else { return }
        selectedBabyId = id
        defaults.set(id.uuidString, forKey: Self.selectedBabyKey)
        await load(household: .skip, quiet: false)
    }

    // MARK: Loading

    private enum HouseholdRead { case required, optional, skip }

    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var lastFetchedAt: Date?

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
            if followsToday { selectedDate = AppTimeZone.appDateString(at: fetchedAt) }
            let date = selectedDate
            let (today, events) = try await session.loadDay(babyId: baby.id, date: date)
            guard mine == generation else { return }
            content = .loaded(TodayRules.buildTodayViewModel(today: today, events: events, fetchedAt: fetchedAt, date: date))
            lastFetchedAt = fetchedAt
        } catch .failed(status: 404) where retryingMissingBaby {
            // The baby was removed on another device: re-read the household, which falls back to
            // the newest baby, and try once more.
            guard mine == generation else { return }
            await load(household: .required, quiet: quiet, retryingMissingBaby: false)
        } catch {
            guard mine == generation, error.message != nil else { return }
            if quiet, case .loaded = content { return }
            content = .failed(error)
        }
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
