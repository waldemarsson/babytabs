import Foundation
import Synchronization
import Testing
@testable import BabyTabs

private let babyId = UUID(uuidString: "11111111-0000-0000-0000-000000000001")!
private let babyPath = "/api/v1/babies/11111111-0000-0000-0000-000000000001"

private func history(_ totals: [Int]) -> String {
    "[" + totals.enumerated().map { #"{"date":"2026-07-\#(String(format: "%02d", $0.offset + 1))","totalMinutes":\#($0.element)}"# }.joined(separator: ",") + "]"
}

private func days(_ request: URLRequest) -> String? {
    request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems?.first { $0.name == "days" }?.value
}

/// The Charts screen's states (PWA `routes/charts/{weight,breastfeeding,sleep}/+page.svelte`).
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ChartsModelTests {
    private let defaults = UserDefaults(suiteName: "charts-\(UUID().uuidString)")!
    /// 23:30 UTC on Jul 30 is already Jul 31 in Stockholm.
    private let now = APIDate.parse("2026-07-30T23:30:00Z")!

    private func model(_ stub: Stub) -> ChartsModel {
        let session = AppSession(client: stub.client(), language: LanguageSetting(defaults: defaults), defaults: defaults)
        let now = now
        return ChartsModel(session: session, babyId: babyId, clock: { now })
    }

    @Test func opensOnTheWeightTab() {
        #expect(model(Stub(routes: [:])).tab == .weight)
    }

    @Test func loadsTheWeights() async {
        let stub = Stub(routes: ["\(babyPath)/weights": .json(#"[{"id":"a","measuredOn":"2026-07-01","grams":3800,"notes":null,"loggedByName":null}]"#)])
        let charts = model(stub)
        await charts.loadWeights()
        #expect(charts.weights == .loaded([Weight(id: "a", measuredOn: "2026-07-01", grams: 3800)]))
    }

    @Test func aFailedWeightLoadShowsItsError() async {
        let stub = Stub(routes: ["\(babyPath)/weights": Reply(status: 500)])
        let charts = model(stub)
        await charts.loadWeights()
        #expect(charts.weights == .failed(.failed(status: 500)))
    }

    @Test func historyDefaultsTo30DaysEndingOnStockholmToday() async throws {
        let stub = Stub(routes: ["\(babyPath)/sleep/history": .json(history([0, 65]))])
        let charts = model(stub)
        #expect(charts.range(.sleep) == .thirty)
        await charts.loadHistory(.sleep)
        let request = try #require(stub.requests(to: "\(babyPath)/sleep/history").first)
        #expect(request.url?.query()?.contains("endDate=2026-07-31") == true)
        #expect(days(request) == "30")
        #expect(charts.history(.sleep) == .ready([DailyDuration(date: "2026-07-01", totalMinutes: 0), DailyDuration(date: "2026-07-02", totalMinutes: 65)]))
    }

    @Test func anAllZeroRangeIsEmpty() async {
        let stub = Stub(routes: ["\(babyPath)/feeds/breast/history": .json(history([0, 0, 0]))])
        let charts = model(stub)
        await charts.loadHistory(.breastfeeding)
        #expect(charts.history(.breastfeeding) == .empty)
    }

    @Test func aFailedHistoryLoadIsAnError() async {
        let stub = Stub(routes: ["\(babyPath)/feeds/breast/history": Reply(status: 502)])
        let charts = model(stub)
        await charts.loadHistory(.breastfeeding)
        #expect(charts.history(.breastfeeding) == .failed)
    }

    @Test func selectingTheCurrentRangeDoesNotReload() async {
        let stub = Stub(routes: ["\(babyPath)/sleep/history": .json(history([5]))])
        let charts = model(stub)
        await charts.loadHistory(.sleep)
        await charts.selectRange(.thirty, for: .sleep)
        #expect(stub.requests(to: "\(babyPath)/sleep/history").count == 1)
        await charts.selectRange(.seven, for: .sleep)
        #expect(stub.requests(to: "\(babyPath)/sleep/history").count == 2)
        #expect(charts.range(.sleep) == .seven)
    }

    @Test func onlyTheLatestRangesResultIsShown() async throws {
        // The 30-day answer is slow and arrives after the 7-day one; it must not replace it.
        let stub = Stub { request in
            guard request.url?.path() == "\(babyPath)/sleep/history" else { return Reply(status: 404) }
            if days(request) == "30" {
                Thread.sleep(forTimeInterval: 0.5)
                return .json(history([30]))
            }
            return .json(history([7]))
        }
        let charts = model(stub)
        let slow = Task { await charts.loadHistory(.sleep) }
        for _ in 0..<200 where stub.requests(to: "\(babyPath)/sleep/history").isEmpty {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(stub.requests(to: "\(babyPath)/sleep/history").count == 1)
        await charts.selectRange(.seven, for: .sleep)
        await slow.value
        #expect(charts.history(.sleep) == .ready([DailyDuration(date: "2026-07-01", totalMinutes: 7)]))
    }
}
