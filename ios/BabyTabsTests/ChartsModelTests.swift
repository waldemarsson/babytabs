import BabyTabsCore
import Foundation
import SwiftData
import Testing

@testable import BabyTabs

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ChartsModelTests {
    /// 23:30 UTC on Jul 30 is already Jul 31 in Stockholm.
    private let now = APIDate.parse("2026-07-30T23:30:00Z")!

    @Test func opensOnTheWeightTabAndLoadsWeights() async throws {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        let logged = try env.store.logWeight(babyId: baby.id, measuredOn: "2026-07-01", grams: 3800)

        let charts = ChartsModel(session: env.session, babyId: baby.id, clock: { now })
        #expect(charts.tab == .weight)
        await charts.loadWeights()
        #expect(charts.weights == .loaded([logged]))
    }

    @Test func missingBabyShowsWeightError() async throws {
        let env = try LocalTestEnv(now: { now })
        let charts = ChartsModel(session: env.session, babyId: UUID(), clock: { now })
        await charts.loadWeights()
        #expect(charts.weights == .failed(.failed))
    }

    @Test func historyDefaultsTo30DaysEndingOnStockholmToday() async throws {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        let sleepStart = APIDate.parse("2026-07-30T10:00:00Z")!
        let sleepEnd = sleepStart.addingTimeInterval(65 * 60)
        env.store.context.insert(
            StoredEvent(
                babyId: baby.id, type: LocalEventType.sleep.rawValue,
                startTime: sleepStart, endTime: sleepEnd, createdAt: sleepStart, updatedAt: sleepEnd, dataJSON: "{}"
            ))
        try env.store.context.save()

        let charts = ChartsModel(session: env.session, babyId: baby.id, clock: { now })
        #expect(charts.range(.sleep) == .thirty)
        await charts.loadHistory(.sleep)
        guard case .ready(let days) = charts.history(.sleep) else {
            Issue.record("Expected ready sleep history")
            return
        }
        #expect(days.count == 30)
        #expect(days.last?.date == "2026-07-31")
        #expect(days.first(where: { $0.date == "2026-07-30" })?.totalMinutes == 65)
    }

    @Test func anAllZeroRangeIsEmpty() async throws {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        let charts = ChartsModel(session: env.session, babyId: baby.id, clock: { now })
        await charts.loadHistory(.breastfeeding)
        #expect(charts.history(.breastfeeding) == .empty)
    }

    @Test func selectingRangeReloadsWithNewDayCount() async throws {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        let sleepStart = APIDate.parse("2026-07-30T10:00:00Z")!
        let sleepEnd = sleepStart.addingTimeInterval(30 * 60)
        env.store.context.insert(
            StoredEvent(
                babyId: baby.id, type: LocalEventType.sleep.rawValue,
                startTime: sleepStart, endTime: sleepEnd, createdAt: sleepStart, updatedAt: sleepEnd, dataJSON: "{}"
            ))
        try env.store.context.save()

        let charts = ChartsModel(session: env.session, babyId: baby.id, clock: { now })
        await charts.loadHistory(.sleep)
        await charts.selectRange(.seven, for: .sleep)
        #expect(charts.range(.sleep) == .seven)
        guard case .ready(let days) = charts.history(.sleep) else {
            Issue.record("Expected ready sleep history")
            return
        }
        #expect(days.count == 7)
    }

    @Test func weightEditModelUpdatesAndDeletesWeightInLocalStore() async throws {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        let weight = try env.store.logWeight(babyId: baby.id, measuredOn: "2026-07-10", grams: 4200, notes: "Morning")

        let edit = WeightEditModel(session: env.session, weight: weight)
        #expect(!edit.canSave)

        edit.gramsText = "4350"
        edit.notes = "After feed"
        #expect(edit.canSave)

        await edit.save()
        #expect(edit.finished)
        #expect(edit.error == nil)
        let updated = try env.store.weights(babyId: baby.id)
        #expect(updated.count == 1)
        #expect(updated.first?.grams == 4350)
        #expect(updated.first?.notes == "After feed")

        let deleteModel = WeightEditModel(session: env.session, weight: try #require(updated.first))
        await deleteModel.delete()
        #expect(deleteModel.finished)
        #expect(try env.store.weights(babyId: baby.id).isEmpty)
    }
}
