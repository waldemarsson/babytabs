import BabyTabsCore
import Foundation
import SwiftData
import Testing

@testable import BabyTabs

@MainActor
struct SleepPredictionStoreTests {
    private let now = SleepFixture.at("2026-11-20", "12:00")

    private func insert(
        _ env: LocalTestEnv, baby: UUID, type: LocalEventType = .sleep, _ start: Date, _ end: Date?,
        deleted: Bool = false
    ) throws {
        let event = StoredEvent(
            babyId: baby, type: type.rawValue, startTime: start, endTime: end,
            createdAt: start, updatedAt: start, loggedByName: "Alex", dataJSON: "{}")
        if deleted { event.deletedAt = start }
        env.store.context.insert(event)
        try env.store.context.save()
    }

    @Test("returns 60 days of live sleeps plus a forgotten running sleep, nothing else")
    func boundedQuery() async throws {
        let env = try LocalTestEnv(now: { [now] in now })
        let baby = try env.seedBaby()
        let other = try env.seedBaby(name: "Rowan")
        let h: TimeInterval = 3600
        let recent = now.addingTimeInterval(-5 * h)
        // Starts before the 60-day window and ends inside its first day: still overlaps it.
        let windowStart = try AppTimeZone.dayRange(AppTimeZone.addDays(-59, to: "2026-11-20")).start
        let straddling = windowStart.addingTimeInterval(-2 * h)
        try insert(env, baby: baby.id, recent, recent.addingTimeInterval(h))
        try insert(env, baby: baby.id, straddling, windowStart.addingTimeInterval(h))
        try insert(env, baby: baby.id, now.addingTimeInterval(-80 * 24 * h), now.addingTimeInterval(-80 * 24 * h + h))
        try insert(env, baby: baby.id, now.addingTimeInterval(-90 * 24 * h), nil)
        try insert(env, baby: baby.id, recent, recent.addingTimeInterval(h / 2), deleted: true)
        try insert(env, baby: baby.id, type: .bottle, recent, nil)
        try insert(env, baby: other.id, recent, recent.addingTimeInterval(h))

        let sleeps = try await env.session.sleepIntervalsForPrediction(babyId: baby.id, asOf: now)
        #expect(Set(sleeps.map(\.start)) == [recent, straddling, now.addingTimeInterval(-90 * 24 * h)])
        #expect(sleeps.contains(SleepInterval(start: now.addingTimeInterval(-90 * 24 * h), end: nil)))
    }
}
