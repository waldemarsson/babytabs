#if DEBUG
import BabyTabsCore
import Foundation
import SwiftData

/// Debug-only launch argument handlers for deterministic local UI testing without a server.
enum LocalSeed {
    static let resetStoreArg = "-babytabs-reset-store"
    static let seedSampleArg = "-babytabs-seed-sample"
    static let seedEmptyBabyArg = "-babytabs-seed-empty-baby"
    /// `-babytabs-seed-sleep-history <awake|awakeRecent|asleep|secondNap|asleepRecent|bothAsleepRecent|pastWindow|evening|bedtime|nightWaking|splitNight|unloggedNight|twoBabies|pattern>`:
    /// three weeks of regular sleep (`pattern`: 100 irregular days, with breastfeeds) plus today's logs for one
    /// nap-prediction state. Pair with `-babytabs-now`; `asleepRecent` (a sleep started 18 minutes
    /// before now) and `awakeRecent` (a nap ending 100 minutes before now) run on the real clock,
    /// which Live Activities and SpringBoard widgets use (SWF-73, SWF-75).
    static let seedSleepHistoryArg = "-babytabs-seed-sleep-history"

    static func applyLaunchArguments(
        _ arguments: [String] = ProcessInfo.processInfo.arguments,
        container: ModelContainer,
        defaults: UserDefaults = .standard,
        now: Date = .now
    ) {
        let shouldReset =
            arguments.contains(resetStoreArg)
            || arguments.contains(seedSampleArg)
            || arguments.contains(seedEmptyBabyArg)
            || arguments.contains(seedSleepHistoryArg)
        guard shouldReset else { return }

        wipe(container: container, defaults: defaults)

        if arguments.contains(seedSampleArg) {
            seedSample(container: container, defaults: defaults, now: now)
        } else if arguments.contains(seedEmptyBabyArg) {
            seedEmptyBaby(container: container, defaults: defaults, now: now)
        } else if let index = arguments.firstIndex(of: seedSleepHistoryArg), arguments.indices.contains(index + 1) {
            seedSleepHistory(arguments[index + 1], container: container, defaults: defaults, now: now)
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
        defaults.removeObject(forKey: LocalProfileStore.napPredictionStorageKey)
        for type in FeedType.allCases { defaults.removeObject(forKey: LocalProfileStore.feedTypeKey(type)) }
        defaults.removeObject(forKey: TodayStore.selectedBabyKey)
        defaults.removeObject(forKey: SharedStorage.pendingSyncKey)
        defaults.removeObject(forKey: LocalStore.selectedHouseholdKey)
        defaults.removeObject(forKey: LocalStore.pendingJoinKey)
        for key in LocalProfileStore.noiseKeys { defaults.removeObject(forKey: key) }
        defaults.removeObject(forKey: LocalProfileStore.monitorSensitivityKey)
        // What one test turned on would otherwise dim the next test's Today or remind it.
        for key in [
            LocalProfileStore.reminderNapKey, LocalProfileStore.reminderNapLeadKey,
            LocalProfileStore.reminderBedtimeKey, LocalProfileStore.reminderVitaminDKey,
            LocalProfileStore.reminderVitaminDMinuteKey, LocalProfileStore.nightModeStorageKey,
            LocalProfileStore.nightModeScheduleStorageKey, LocalProfileStore.nightModeCustomStorageKey,
            LocalProfileStore.nightModeFromStorageKey, LocalProfileStore.nightModeToStorageKey,
        ] {
            defaults.removeObject(forKey: key)
        }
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

    private static func seedSleepHistory(
        _ scenario: String, container: ModelContainer, defaults: UserDefaults, now: Date
    ) {
        let profile = LocalProfileStore(defaults: defaults)
        profile.setName("Alex")
        let store = LocalStore(container: container, profile: profile, now: { now })
        guard (try? store.createHousehold()) != nil else { return }
        let today = AppTimeZone.appDateString(at: now)
        let birthDate = (try? AppTimeZone.addDays(-170, to: today)) ?? today
        guard let baby = try? store.addBaby(name: "Freja", birthDate: birthDate, dueDate: nil, avatarColor: .sage)
        else { return }

        func at(_ day: String, _ minutes: Int) -> Date? {
            guard let (start, _) = try? AppTimeZone.dayRange(day) else { return nil }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = AppTimeZone.current
            return calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: start)
        }
        func sleep(_ day: String, _ from: Int, _ to: Int?) {
            guard let start = at(day, from) else { return }
            let end = to.flatMap { at(day, $0) }
            store.context.insert(
                StoredEvent(
                    babyId: baby.id, type: LocalEventType.sleep.rawValue, startTime: start, endTime: end,
                    createdAt: start, updatedAt: end ?? start, loggedByName: "Alex", dataJSON: "{}"
                ))
        }
        let naps = [(9 * 60, 10 * 60 + 15), (12 * 60 + 45, 14 * 60), (16 * 60 + 30, 17 * 60)]
        // pattern (Trends): 100 days, bedtimes that drift and are 20 minutes earlier the last two weeks,
        // nights split by one or two logged wakings, and no sleep at all on the day 9 days back.
        let pattern = scenario == "pattern"
        for offset in stride(from: pattern ? 100 : 21, through: 1, by: -1) {
            if pattern && offset == 9 { continue }
            guard let day = try? AppTimeZone.addDays(-offset, to: today),
                let next = try? AppTimeZone.addDays(1, to: day),
                let bed = at(day, 19 * 60 + 30 + (pattern ? offset * 17 % 50 - (offset > 14 ? 25 : 45) : 0)),
                // nightWaking: last night's sleep ended at 02:00 (run it with a clock after that).
                // splitNight: it ended at 00:30, and the baby sleeps again since 00:50.
                let wake = at(
                    next,
                    offset == 1 && scenario == "nightWaking"
                        ? 2 * 60
                        : offset == 1 && scenario == "splitNight"
                            ? 30 : 6 * 60 + 30 - (pattern ? offset % 4 * 10 : 0))
            else { continue }
            for nap in naps { sleep(day, nap.0, nap.1) }
            // bedtime: asleep since 19:30, also with a clock past midnight.
            if scenario == "bedtime" && offset == 1 && wake > now {
                sleep(day, 19 * 60 + 30, nil)
                continue
            }
            if (pattern && offset == 10) || (scenario == "unloggedNight" && offset == 1) { continue }
            var pieces = [(bed, wake)]
            if pattern, offset % 2 == 0, let up = at(next, 40), let down = at(next, 60) {
                pieces = [(bed, up), (down, wake)]
                if offset % 3 == 0, let up2 = at(next, 3 * 60 + 30), let down2 = at(next, 3 * 60 + 50) {
                    pieces = [(bed, up), (down, up2), (down2, wake)]
                }
            }
            for (start, end) in pieces {
                store.context.insert(
                    StoredEvent(
                        babyId: baby.id, type: LocalEventType.sleep.rawValue, startTime: start, endTime: end,
                        createdAt: start, updatedAt: end, loggedByName: "Alex", dataJSON: "{}"
                    ))
            }
        }
        if pattern {
            // Six feeds a day with a pause between the sides, 2 minutes shorter each the last two weeks.
            for offset in 0...100 {
                guard let day = try? AppTimeZone.addDays(-offset, to: today) else { continue }
                for (index, minute) in [7 * 60, 10 * 60 + 30, 12 * 60 + 15, 14 * 60 + 15, 17 * 60 + 20, 19 * 60]
                    .enumerated()
                {
                    guard let start = at(day, minute), start.addingTimeInterval(30 * 60) < now else { continue }
                    let first = 10 + (offset + index) % 4 + (offset > 14 ? 2 : 0)
                    let pause = start.addingTimeInterval(Double(first) * 60)
                    let end = pause.addingTimeInterval(Double(3 + 5 + (offset * 3 + index) % 4) * 60)
                    let segments = [
                        BreastSegment(side: index % 2 == 0 ? .left : .right, startedAt: start, endedAt: pause),
                        BreastSegment(
                            side: index % 2 == 0 ? .right : .left, startedAt: pause.addingTimeInterval(3 * 60),
                            endedAt: end),
                    ]
                    store.context.insert(
                        StoredEvent(
                            babyId: baby.id, type: LocalEventType.breast.rawValue, startTime: start, endTime: end,
                            createdAt: start, updatedAt: end, loggedByName: "Alex",
                            dataJSON: LocalEventJSON.encode(BreastFeedPayload(segments: segments))))
                }
            }
        }
        switch scenario {
        case "asleep": sleep(today, 9 * 60, nil)
        case "secondNap":
            sleep(today, 9 * 60, 10 * 60 + 15)
            sleep(today, 12 * 60 + 40, nil)
        case "asleepRecent", "bothAsleepRecent":
            var babyIds = [baby.id]
            if scenario == "bothAsleepRecent" {
                let earlier = LocalStore(container: container, profile: profile, now: { now.addingTimeInterval(-3600) })
                if let rowan = try? earlier.addBaby(
                    name: "Rowan", birthDate: birthDate, dueDate: nil, avatarColor: .peach)
                {
                    babyIds.append(rowan.id)
                }
            }
            let start = now.addingTimeInterval(-18 * 60)
            for id in babyIds {
                store.context.insert(
                    StoredEvent(
                        babyId: id, type: LocalEventType.sleep.rawValue, startTime: start, endTime: nil,
                        createdAt: start, updatedAt: start, loggedByName: "Alex", dataJSON: "{}"))
            }
        case "awakeRecent":
            let end = now.addingTimeInterval(-100 * 60)
            let start = end.addingTimeInterval(-75 * 60)
            store.context.insert(
                StoredEvent(
                    babyId: baby.id, type: LocalEventType.sleep.rawValue, startTime: start, endTime: end,
                    createdAt: start, updatedAt: end, loggedByName: "Alex", dataJSON: "{}"))
        case "nightWaking": break
        case "bedtime":
            guard let bed = at(today, 19 * 60 + 30), bed < now else { break }
            sleep(today, 9 * 60, 10 * 60 + 15)
            sleep(today, 19 * 60 + 30, nil)
        case "splitNight": sleep(today, 50, nil)
        case "twoBabies":
            // A second baby with no sleep logged, added earlier so Freja stays the default (newest).
            sleep(today, 9 * 60, 10 * 60 + 15)
            let earlier = LocalStore(container: container, profile: profile, now: { now.addingTimeInterval(-3600) })
            _ = try? earlier.addBaby(name: "Rowan", birthDate: birthDate, dueDate: nil, avatarColor: .peach)
        case "pastWindow": sleep(today, 9 * 60, 10 * 60 + 15)
        case "evening":
            sleep(today, 9 * 60, 10 * 60 + 15)
            sleep(today, 12 * 60 + 45, 14 * 60)
            sleep(today, 16 * 60 + 30, 16 * 60 + 50)
        default: sleep(today, 9 * 60, 10 * 60 + 15)
        }
        try? store.context.save()
    }

    private static func seedSample(container: ModelContainer, defaults: UserDefaults, now: Date) {
        let profile = LocalProfileStore(defaults: defaults)
        profile.setName("Alex")
        let store = LocalStore(container: container, profile: profile, now: { now })
        guard (try? store.createHousehold()) != nil else { return }

        let today = AppTimeZone.appDateString(at: now)
        let birthDate = (try? AppTimeZone.addDays(-70, to: today)) ?? today
        guard let baby = try? store.addBaby(name: "Freja", birthDate: birthDate, dueDate: nil, avatarColor: .sage)
        else { return }

        // Yesterday: bottle + diaper, intentionally no Vitamin D so "Missed yesterday" appears on Today.
        if let yesterday = try? AppTimeZone.previousDateString(today),
            let (yStart, _) = try? AppTimeZone.dayRange(yesterday)
        {
            _ = try? store.logBottle(babyId: baby.id, amountMl: 90, fedAt: yStart.addingTimeInterval(10 * 3600))
            _ = try? store.logDiaper(
                babyId: baby.id, pee: true, poop: false, size: .small, changedAt: yStart.addingTimeInterval(14 * 3600))
        }

        // Today: completed sleep, completed breastfeed, bottle, diaper (anchored safely before `now`).
        let sleepStart = now.addingTimeInterval(-3 * 3600)
        let sleepEnd = sleepStart.addingTimeInterval(45 * 60)
        let bfStart = now.addingTimeInterval(-2 * 3600)
        let bfMid = bfStart.addingTimeInterval(10 * 60)
        let bfEnd = bfMid.addingTimeInterval(8 * 60)

        let context = store.context
        context.insert(
            StoredEvent(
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
        context.insert(
            StoredEvent(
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
        _ = try? store.logDiaper(
            babyId: baby.id, pee: true, poop: true, size: .large, changedAt: now.addingTimeInterval(-20 * 60))

        // Weights: 3 measurements for chart line + deltas + edit/delete testing.
        if let d1 = try? AppTimeZone.addDays(-56, to: today),
            let d2 = try? AppTimeZone.addDays(-28, to: today),
            let d3 = try? AppTimeZone.addDays(-7, to: today)
        {
            _ = try? store.logWeight(babyId: baby.id, measuredOn: d1, grams: 3800)
            _ = try? store.logWeight(babyId: baby.id, measuredOn: d2, grams: 4650)
            _ = try? store.logWeight(babyId: baby.id, measuredOn: d3, grams: 5200)
        }

        // Leap 1 completed.
        _ = try? store.setLeapMark(babyId: baby.id, leapNumber: 1, mark: .completed)
    }
}
#endif
