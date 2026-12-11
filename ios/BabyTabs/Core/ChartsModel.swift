import BabyTabsCore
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
            let loaded =
                tab == .sleep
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

/// Edit and delete state for an existing weight entry.
@Observable
final class WeightEditModel {
    enum Action: Equatable { case save, delete }

    let original: Weight
    var gramsText: String
    var date: Date
    var notes: String
    private(set) var pending: Action?
    private(set) var error: FlowError?
    private(set) var finished = false

    @ObservationIgnored private let session: AppSession

    init(session: AppSession, weight: Weight) {
        self.session = session
        self.original = weight
        self.gramsText = String(weight.grams)
        self.date = (try? AppTimeZone.dayRange(weight.measuredOn).start) ?? .now
        self.notes = weight.notes ?? ""
    }

    var measuredOnString: String {
        AppTimeZone.appDateString(at: date)
    }

    var trimmedNotes: String {
        notes.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var canSave: Bool {
        guard pending == nil, let grams = WeightRules.grams(gramsText) else { return false }
        return grams != original.grams
            || measuredOnString != original.measuredOn
            || trimmedNotes != (original.notes ?? "")
    }

    func save() async {
        guard canSave, let grams = WeightRules.grams(gramsText) else { return }
        pending = .save
        error = nil
        let nextGrams = grams != original.grams ? grams : nil
        let nextDate = measuredOnString != original.measuredOn ? measuredOnString : nil
        let nextNotes = trimmedNotes != (original.notes ?? "") ? trimmedNotes : nil
        do throws(FlowError) {
            _ = try await session.editWeight(
                eventId: original.id, measuredOn: nextDate, grams: nextGrams, notes: nextNotes)
            finished = true
        } catch .eventGone {
            finished = true
        } catch {
            self.error = error
        }
        pending = nil
    }

    func delete() async {
        guard pending == nil else { return }
        pending = .delete
        error = nil
        do throws(FlowError) {
            try await session.deleteWeight(eventId: original.id)
            finished = true
        } catch {
            self.error = error
        }
        pending = nil
    }
}
