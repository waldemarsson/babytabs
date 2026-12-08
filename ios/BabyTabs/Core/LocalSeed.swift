#if DEBUG
import Foundation
import SwiftData

/// Debug-only launch argument handlers for deterministic local UI testing without a server.
enum LocalSeed {
    static let resetStoreArg = "-babytabs-reset-store"
    static let seedSampleArg = "-babytabs-seed-sample"
    static let seedEmptyBabyArg = "-babytabs-seed-empty-baby"

    static func applyLaunchArguments(
        _ arguments: [String] = ProcessInfo.processInfo.arguments,
        container: ModelContainer,
        defaults: UserDefaults = .standard,
        now: Date = .now
    ) {
        let shouldReset = arguments.contains(resetStoreArg)
            || arguments.contains(seedSampleArg)
            || arguments.contains(seedEmptyBabyArg)
        guard shouldReset else { return }

        wipe(container: container, defaults: defaults)

        if arguments.contains(seedSampleArg) {
            seedSample(container: container, defaults: defaults, now: now)
        } else if arguments.contains(seedEmptyBabyArg) {
            seedEmptyBaby(container: container, defaults: defaults, now: now)
        }
    }

    static func wipe(container: ModelContainer, defaults: UserDefaults) {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        try? context.delete(model: StoredHousehold.self)
        try? context.delete(model: StoredBaby.self)
        try? context.delete(model: StoredEvent.self)
        try? context.delete(model: StoredLeapMark.self)
        try? context.save()

        defaults.removeObject(forKey: LocalProfileStore.nameStorageKey)
        defaults.removeObject(forKey: LanguageSetting.storageKey)
        defaults.removeObject(forKey: TodayStore.selectedBabyKey)
    }

    private static func seedEmptyBaby(container: ModelContainer, defaults: UserDefaults, now: Date) {
        let profile = LocalProfileStore(defaults: defaults)
        profile.setName("Alex")
        let store = LocalStore(container: container, profile: profile, now: { now })
        _ = try? store.createHousehold()
        let today = AppTimeZone.appDateString(at: now)
        let birthDate = (try? AppTimeZone.addDays(-70, to: today)) ?? today
        _ = try? store.addBaby(name: "Freja", birthDate: birthDate, dueDate: nil, avatarColor: .sage)
    }

    private static func seedSample(container: ModelContainer, defaults: UserDefaults, now: Date) {
        let profile = LocalProfileStore(defaults: defaults)
        profile.setName("Alex")
        let store = LocalStore(container: container, profile: profile, now: { now })
        guard (try? store.createHousehold()) != nil else { return }

        let today = AppTimeZone.appDateString(at: now)
        let birthDate = (try? AppTimeZone.addDays(-70, to: today)) ?? today
        guard let baby = try? store.addBaby(name: "Freja", birthDate: birthDate, dueDate: nil, avatarColor: .sage) else { return }

        // Yesterday: bottle + diaper, intentionally no Vitamin D so "Missed yesterday" appears on Today.
        if let yesterday = try? AppTimeZone.previousDateString(today),
           let (yStart, _) = try? AppTimeZone.dayRange(yesterday) {
            _ = try? store.logBottle(babyId: baby.id, amountMl: 90, fedAt: yStart.addingTimeInterval(10 * 3600))
            _ = try? store.logDiaper(babyId: baby.id, pee: true, poop: false, size: .small, changedAt: yStart.addingTimeInterval(14 * 3600))
        }

        // Today: completed sleep, completed breastfeed, bottle, diaper (anchored safely before `now`).
        let sleepStart = now.addingTimeInterval(-3 * 3600)
        let sleepEnd = sleepStart.addingTimeInterval(45 * 60)
        let bfStart = now.addingTimeInterval(-2 * 3600)
        let bfMid = bfStart.addingTimeInterval(10 * 60)
        let bfEnd = bfMid.addingTimeInterval(8 * 60)

        let context = store.context
        context.insert(StoredEvent(
            babyId: baby.id,
            type: LocalEventType.sleep.rawValue,
            startTime: sleepStart,
            endTime: sleepEnd,
            createdAt: sleepStart,
            updatedAt: sleepEnd,
            loggedByName: "Alex",
            dataJSON: "{}"
        ))
        let bfPayload = BreastFeedPayload(
            segments: [
                BreastSegment(side: .left, startedAt: bfStart, endedAt: bfMid),
                BreastSegment(side: .right, startedAt: bfMid, endedAt: bfEnd),
            ],
            recommendedStartSide: nil
        )
        context.insert(StoredEvent(
            babyId: baby.id,
            type: LocalEventType.breast.rawValue,
            startTime: bfStart,
            endTime: bfEnd,
            createdAt: bfStart,
            updatedAt: bfEnd,
            loggedByName: "Alex",
            dataJSON: LocalEventJSON.encode(bfPayload)
        ))
        try? context.save()

        _ = try? store.logBottle(babyId: baby.id, amountMl: 120, fedAt: now.addingTimeInterval(-45 * 60))
        _ = try? store.logDiaper(babyId: baby.id, pee: true, poop: true, size: .large, changedAt: now.addingTimeInterval(-20 * 60))

        // Weights: 3 measurements for chart line + deltas + edit/delete testing.
        if let d1 = try? AppTimeZone.addDays(-56, to: today),
           let d2 = try? AppTimeZone.addDays(-28, to: today),
           let d3 = try? AppTimeZone.addDays(-7, to: today) {
            _ = try? store.logWeight(babyId: baby.id, measuredOn: d1, grams: 3800)
            _ = try? store.logWeight(babyId: baby.id, measuredOn: d2, grams: 4650)
            _ = try? store.logWeight(babyId: baby.id, measuredOn: d3, grams: 5200)
        }

        // Leap 1 completed.
        _ = try? store.setLeapMark(babyId: baby.id, leapNumber: 1, mark: .completed)
    }
}
#endif
