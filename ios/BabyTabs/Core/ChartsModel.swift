import Foundation
import Observation

/// The Charts screen (PWA `routes/charts/{weight,breastfeeding,sleep}/+page.svelte`): the weight
/// list and the two daily-duration histories for one baby.
@Observable
final class ChartsModel {
    enum Tab: Hashable, CaseIterable { case weight, breastfeeding, sleep }

    enum Weights: Equatable {
        case loading
        case loaded([Weight])
        case failed(FlowError)
    }

    enum History: Equatable {
        case loading
        case ready([DailyDuration])
        /// Every day in range is zero.
        case empty
        case failed
    }

    var tab = Tab.weight
    private(set) var weights = Weights.loading

    @ObservationIgnored let session: AppSession
    @ObservationIgnored let babyId: UUID
    @ObservationIgnored private let clock: @Sendable () -> Date

    init(session: AppSession, babyId: UUID, clock: @escaping @Sendable () -> Date = Date.init) {
        self.session = session
        self.babyId = babyId
        self.clock = clock
    }

    /// The selected range per history tab; 30 days until changed (PWA `historyDays`).
    func range(_ tab: Tab) -> HistoryDays { ranges[tab] ?? .thirty }

    func history(_ tab: Tab) -> History { histories[tab] ?? .loading }

    /// A reload keeps the list on screen until the answer arrives.
    func loadWeights() async {
        do throws(FlowError) {
            weights = .loaded(try await session.weights(babyId: babyId))
        } catch {
            weights = .failed(error)
        }
    }

    /// Only the latest request's answer is shown, so a slow earlier range can't replace a newer one.
    func loadHistory(_ tab: Tab) async {
        guard tab != .weight else { return }
        let id = (requestIds[tab] ?? 0) + 1
        requestIds[tab] = id
        histories[tab] = .loading
        let endDate = AppTimeZone.appDateString(at: clock())
        let days = range(tab)
        let result: History
        do throws(FlowError) {
            let loaded = tab == .sleep
                ? try await session.sleepHistory(babyId: babyId, endDate: endDate, days: days)
                : try await session.breastfeedingHistory(babyId: babyId, endDate: endDate, days: days)
            result = loaded.allSatisfy { $0.totalMinutes == 0 } ? .empty : .ready(loaded)
        } catch {
            result = .failed
        }
        if requestIds[tab] == id { histories[tab] = result }
    }

    func selectRange(_ days: HistoryDays, for tab: Tab) async {
        guard range(tab) != days else { return }
        ranges[tab] = days
        await loadHistory(tab)
    }

    private var ranges: [Tab: HistoryDays] = [:]
    private var histories: [Tab: History] = [:]
    @ObservationIgnored private var requestIds: [Tab: Int] = [:]
}
