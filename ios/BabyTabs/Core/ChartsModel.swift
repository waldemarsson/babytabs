import BabyTabsCore
import Foundation
import Observation

/// The Trends screen's three pages for one baby. Sleep and Breastfeeding each have one range that drives
/// everything on the page; Weight shows every weight.
@Observable
final class ChartsModel {
    enum Tab: Hashable, CaseIterable { case sleep, breastfeeding, weight }

    enum Weights: Equatable {
        case loading
        case loaded([Weight])
        case failed(FlowError)
    }

    enum Page<Stats: Equatable>: Equatable {
        case loading
        case ready(Stats)
        /// Nothing logged in range.
        case empty
        case failed
    }

    var tab = Tab.sleep
    private(set) var weights = Weights.loading
    private(set) var sleep = Page<SleepPatternStats>.loading
    private(set) var breastfeeding = Page<BreastfeedingStats>.loading
    private(set) var sleepRange = HistoryDays.fourteen
    private(set) var breastfeedingRange = HistoryDays.fourteen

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

    /// A reload keeps the page on screen until the answer arrives; only a first load shows `.loading`.
    func load(_ tab: Tab) async {
        switch tab {
        case .sleep: await loadSleep()
        case .breastfeeding: await loadBreastfeeding()
        case .weight: await loadWeights()
        }
    }

    func selectSleepRange(_ days: HistoryDays) async {
        guard sleepRange != days else { return }
        sleepRange = days
        await loadSleep()
    }

    func selectBreastfeedingRange(_ days: HistoryDays) async {
        guard breastfeedingRange != days else { return }
        breastfeedingRange = days
        await loadBreastfeeding()
    }

    /// The bar or day a chart keeps selected after new data: a reload (a sync, today's minutes
    /// growing) keeps the one the parent is reading; a range that no longer has its date clears it.
    static func keptSelection(_ selected: String?, in dates: [String]) -> String? {
        selected.flatMap { dates.contains($0) ? $0 : nil }
    }

    private func loadWeights() async {
        do throws(FlowError) {
            weights = .loaded(try await session.weights(babyId: babyId))
        } catch {
            weights = .failed(error)
        }
    }

    // Only the latest request's answer is shown, so a slow earlier range can't replace a newer one. Both
    // read twice the range: the sentence compares it with the days before.

    private func loadSleep() async {
        sleepRequest += 1
        let id = sleepRequest
        let now = clock()
        let days = sleepRange.rawValue
        let result: Page<SleepPatternStats>
        do throws(FlowError) {
            // Read fresh: the other caregiver may have changed the night window since this screen opened.
            let rule = try await session.babyDays(baby: session.baby(id: babyId), days: days * 2, now: now)
            let stats = SleepPatternStats(
                rule: rule, days: days, ageDays: max(0, LeapSchedule.daysBetween(birthDate, rule.lastChartDate) ?? 0))
            result = stats.days.contains(where: \.isLogged) ? .ready(stats) : .empty
        } catch {
            result = .failed
        }
        if sleepRequest == id { sleep = result }
    }

    private func loadBreastfeeding() async {
        breastfeedingRequest += 1
        let id = breastfeedingRequest
        let now = clock()
        let days = breastfeedingRange.rawValue
        let result: Page<BreastfeedingStats>
        do throws(FlowError) {
            let rule = try await session.babyDays(baby: session.baby(id: babyId), days: days * 2, now: now)
            let feeds = try await session.finishedBreastfeeds(babyId: babyId, days: days * 2, now: now)
            let stats = BreastfeedingStats(feeds: feeds, rule: rule, days: days)
            result = stats.days.contains { $0.totalMinutes > 0 } ? .ready(stats) : .empty
        } catch {
            result = .failed
        }
        if breastfeedingRequest == id { breastfeeding = result }
    }

    @ObservationIgnored private var sleepRequest = 0
    @ObservationIgnored private var breastfeedingRequest = 0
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
