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

    /// The Sleep tab's two charts (SWF-70): the pattern raster and the daily totals.
    enum SleepChart: Hashable { case pattern, totals }

    enum SleepStats: Equatable {
        case loading
        case ready(SleepPatternStats)
        /// Nothing logged in range.
        case empty
        case failed
    }

    var tab = Tab.weight
    private(set) var weights = Weights.loading

    @ObservationIgnored let session: AppSession
    @ObservationIgnored let babyId: UUID
    @ObservationIgnored private let birthDate: String
    @ObservationIgnored private let clock: @Sendable () -> Date

    init(session: AppSession, babyId: UUID, birthDate: String, clock: @escaping @Sendable () -> Date = Date.init) {
        self.session = session
        self.babyId = babyId
        self.birthDate = birthDate
        self.clock = clock
    }

    /// The selected range per history tab; 30 days until changed (PWA `historyDays`).
    func range(_ tab: Tab) -> HistoryDays { ranges[tab] ?? .thirty }

    func history(_ tab: Tab) -> History { histories[tab] ?? .loading }

    private(set) var patternRange = SleepPatternDays.fourteen

    func sleepStats(_ chart: SleepChart) -> SleepStats { sleepStats[chart] ?? .loading }

    func selectPatternRange(_ days: SleepPatternDays) async {
        guard patternRange != days else { return }
        patternRange = days
        await loadSleep(.pattern)
    }

    /// A reload keeps the list on screen until the answer arrives.
    func loadWeights() async {
        do throws(FlowError) {
            weights = .loaded(try await session.weights(babyId: babyId))
        } catch {
            weights = .failed(error)
        }
    }

    /// Only the latest request's answer is shown, so a slow earlier range can't replace a newer one.
    /// A reload keeps the chart on screen until that answer arrives; only a first load shows `.loading`.
    func loadHistory(_ tab: Tab) async {
        switch tab {
        case .weight: return
        case .sleep:
            await loadSleep(.pattern)
            await loadSleep(.totals)
            return
        case .breastfeeding: break
        }
        let id = (requestIds[tab] ?? 0) + 1
        requestIds[tab] = id
        let days = range(tab)
        let now = clock()
        let result: History
        do throws(FlowError) {
            let rule = try await session.babyDays(baby: session.baby(id: babyId), days: days.rawValue, now: now)
            let loaded = try await session.breastfeedingHistory(
                babyId: babyId, endDate: rule.lastChartDate, days: days, rule: rule)
            result = loaded.allSatisfy { $0.totalMinutes == 0 } ? .empty : .ready(loaded)
        } catch {
            result = .failed
        }
        if requestIds[tab] == id { histories[tab] = result }
    }

    func selectRange(_ days: HistoryDays, for tab: Tab) async {
        guard range(tab) != days else { return }
        ranges[tab] = days
        if tab == .sleep { await loadSleep(.totals) } else { await loadHistory(tab) }
    }

    /// The bar or day a chart keeps selected after new data: a reload (a sync, today's minutes
    /// growing) keeps the one the parent is reading; a range that no longer has its date clears it.
    static func keptSelection(_ selected: String?, in dates: [String]) -> String? {
        selected.flatMap { dates.contains($0) ? $0 : nil }
    }

    /// Fetches 6 days before the range too, so its first days get a full 7-day average.
    private func loadSleep(_ chart: SleepChart) async {
        let id = (sleepRequestIds[chart] ?? 0) + 1
        sleepRequestIds[chart] = id
        let now = clock()
        let days = chart == .pattern ? patternRange.rawValue : range(.sleep).rawValue
        let result: SleepStats
        do throws(FlowError) {
            // Read fresh: the other caregiver may have changed the night window since this screen opened.
            let baby = try await session.baby(id: babyId)
            let rule = try await session.babyDays(baby: baby, days: days + 6, now: now)
            let stats = SleepPatternStats(
                rule: rule, days: days, ageDays: max(0, LeapSchedule.daysBetween(birthDate, rule.lastChartDate) ?? 0))
            result = stats.days.contains(where: \.isLogged) ? .ready(stats) : .empty
        } catch {
            result = .failed
        }
        if sleepRequestIds[chart] == id { sleepStats[chart] = result }
    }

    private var ranges: [Tab: HistoryDays] = [:]
    private var histories: [Tab: History] = [:]
    private var sleepStats: [SleepChart: SleepStats] = [:]
    @ObservationIgnored private var requestIds: [Tab: Int] = [:]
    @ObservationIgnored private var sleepRequestIds: [SleepChart: Int] = [:]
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
