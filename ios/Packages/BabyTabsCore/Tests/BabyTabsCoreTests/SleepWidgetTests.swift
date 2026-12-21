import Foundation
import Testing

@testable import BabyTabsCore

struct SleepWidgetTests {
    static let day = "2026-12-11"
    static let stockholm = AppTimeZone.defaultZone
    static let newYork = TimeZone(identifier: "America/New_York")!

    static func babyInput(
        id: UUID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
        name: String = "Freja",
        birthDate: String = "2026-06-01",
        sleeps: [SleepInterval],
        activeSleepEventId: UUID? = nil,
        overrides: SleepPlanOverrides = .auto,
        nightWindow: NightWindow = .default
    ) -> SleepWidgetBabyInput {
        SleepWidgetBabyInput(
            id: id,
            name: name,
            birthDate: birthDate,
            dueDate: nil,
            overrides: overrides,
            sleeps: sleeps,
            activeSleepEventId: activeSleepEventId,
            nightWindow: nightWindow
        )
    }

    static func snapshots(from entries: [SleepWidgetTimelineEntry]) -> [SleepWidgetSnapshot] {
        entries.compactMap { entry in
            if case .ready(let snapshot) = entry.content { return snapshot }
            return nil
        }
    }

    @Test func emptyBabiesProducesNeedsSetup() {
        let now = SleepFixture.at(Self.day, "11:00")
        let entries = SleepWidgetTimelineBuilder.buildTimeline(
            tracksSleep: true,
            babies: [],
            configuredBabyId: nil,
            selectedBabyId: nil,
            showsNapPrediction: true,
            now: now,
            zone: Self.stockholm
        )
        #expect(entries == [SleepWidgetTimelineEntry(date: now, content: .needsSetup)])
    }

    @Test func tracksSleepOffProducesSleepTrackingOff() {
        let now = SleepFixture.at(Self.day, "11:00")
        let baby = Self.babyInput(name: "Rowan", sleeps: [])
        let entries = SleepWidgetTimelineBuilder.buildTimeline(
            tracksSleep: false,
            babies: [baby],
            configuredBabyId: nil,
            selectedBabyId: nil,
            showsNapPrediction: true,
            now: now,
            zone: Self.stockholm
        )
        #expect(entries == [SleepWidgetTimelineEntry(date: now, content: .sleepTrackingOff(babyName: "Rowan"))])
    }

    @Test func resolvesPinnedSelectedNewestAndRemovedBabyFallback() {
        let first = Self.babyInput(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, name: "A", sleeps: [])
        let second = Self.babyInput(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, name: "B", sleeps: [])
        let missing = UUID(uuidString: "00000000-0000-0000-0000-000000000099")!

        // Pinned baby wins over selected.
        let pinned = SleepWidgetTimelineBuilder.resolveBaby(
            babies: [first, second], configuredBabyId: first.id, selectedBabyId: second.id)
        #expect(pinned?.baby.id == first.id)
        #expect(pinned?.isPinned == true)

        // Removed pinned baby falls back to selected baby.
        let fallbackSelected = SleepWidgetTimelineBuilder.resolveBaby(
            babies: [first, second], configuredBabyId: missing, selectedBabyId: first.id)
        #expect(fallbackSelected?.baby.id == first.id)
        #expect(fallbackSelected?.isPinned == false)

        // Unset selected falls back to newest (last).
        let fallbackLast = SleepWidgetTimelineBuilder.resolveBaby(
            babies: [first, second], configuredBabyId: nil, selectedBabyId: nil)
        #expect(fallbackLast?.baby.id == second.id)
        #expect(fallbackLast?.isPinned == false)

        // Single unpinned baby hides baby name; pinned or multi-baby shows it.
        let now = SleepFixture.at(Self.day, "11:00")
        let singleUnpinned = Self.snapshots(
            from: SleepWidgetTimelineBuilder.buildTimeline(
                tracksSleep: true, babies: [first], configuredBabyId: nil, selectedBabyId: first.id,
                showsNapPrediction: true, now: now, zone: Self.stockholm))
        #expect(singleUnpinned.first?.showBabyName == false)

        let singlePinned = Self.snapshots(
            from: SleepWidgetTimelineBuilder.buildTimeline(
                tracksSleep: true, babies: [first], configuredBabyId: first.id, selectedBabyId: first.id,
                showsNapPrediction: true, now: now, zone: Self.stockholm))
        #expect(singlePinned.first?.showBabyName == true)

        let multiUnpinned = Self.snapshots(
            from: SleepWidgetTimelineBuilder.buildTimeline(
                tracksSleep: true, babies: [first, second], configuredBabyId: nil, selectedBabyId: first.id,
                showsNapPrediction: true, now: now, zone: Self.stockholm))
        #expect(multiUnpinned.first?.showBabyName == true)
    }

    @Test func awakeTimelineSchedulesBeforeWindowOpenPastAndNoSleepSince() {
        let sleeps =
            SleepFixture.regularDays(before: Self.day, count: 14) + [
                SleepFixture.sleep(Self.day, "09:00", "10:15")
            ]
        let baby = Self.babyInput(sleeps: sleeps)
        // Expected next nap is around 12:35–12:55; starting at 12:00 places all 4 states inside 3 h.
        let now = SleepFixture.at(Self.day, "12:00")
        let pred = SleepPredictionEngine.predict(
            birthDate: baby.birthDate, dueDate: nil, sleeps: sleeps, now: now, zone: Self.stockholm)
        let nextNap = pred.nextNap!

        let entries = SleepWidgetTimelineBuilder.buildTimeline(
            tracksSleep: true,
            babies: [baby],
            configuredBabyId: nil,
            selectedBabyId: baby.id,
            showsNapPrediction: true,
            now: now,
            zone: Self.stockholm
        )
        #expect(entries.count <= SleepWidgetTimelineBuilder.maxEntries)
        for pair in zip(entries, entries.dropFirst()) {
            #expect(pair.0.date < pair.1.date)
        }

        let snaps = Self.snapshots(from: entries)
        #expect(snaps.contains { $0.phase == .beforeWindow && $0.target == .nap && $0.noSleepSince == nil })
        #expect(snaps.contains { $0.phase == .windowOpen && $0.target == .nap && $0.noSleepSince == nil })
        #expect(snaps.contains { $0.phase == .pastWindow && $0.target == .nap && $0.noSleepSince == nil })
        #expect(snaps.contains { $0.noSleepSince != nil && $0.window == nil && $0.phase == nil && $0.track == nil })

        // Exact windowStart and windowEnd + 1s boundaries are present.
        let dates = entries.map(\.date)
        #expect(dates.contains { abs($0.timeIntervalSince(nextNap.windowStart)) < 0.5 })
        #expect(dates.contains { abs($0.timeIntervalSince(nextNap.windowEnd.addingTimeInterval(1))) < 0.5 })
    }

    @Test func asleepNapUpdatesTodayTotalAndFlipsToNightAt2200() {
        let activeId = UUID(uuidString: "00000000-0000-0000-0000-0000000000aa")!
        let sleeps =
            SleepFixture.regularDays(before: Self.day, count: 14) + [
                SleepFixture.sleep(Self.day, "09:00", "10:15"),
                SleepFixture.sleep(Self.day, "21:40", nil),
            ]
        let baby = Self.babyInput(sleeps: sleeps, activeSleepEventId: activeId)
        let now = SleepFixture.at(Self.day, "21:50")
        let entries = SleepWidgetTimelineBuilder.buildTimeline(
            tracksSleep: true,
            babies: [baby],
            configuredBabyId: nil,
            selectedBabyId: baby.id,
            showsNapPrediction: true,
            now: now,
            zone: Self.stockholm
        )
        let snaps = Self.snapshots(from: entries)
        #expect(entries.count <= SleepWidgetTimelineBuilder.maxEntries)

        // Running sleep starts as active nap or night depending on prediction, and ticks upward
        // before midnight, then resets to only post-midnight minutes on the new day.
        let nextDay = try! AppTimeZone.addDays(1, to: Self.day)
        let midnight = SleepFixture.at(nextDay, "00:00")
        let first = snaps.first!
        #expect(first.stopEventId == activeId)
        let beforeMidnight = snaps.last { $0.date < midnight }!
        #expect(beforeMidnight.todaySleepMinutes > first.todaySleepMinutes)

        // After 22:00:01 the unmarked running sleep must be night sleep.
        let afterTen = snaps.first { $0.date >= SleepFixture.at(Self.day, "22:00").addingTimeInterval(1) }!
        if case .asleep(_, _, let kind) = afterTen.status {
            #expect(kind == .night)
        } else {
            Issue.record("Expected asleep status after 22:00, got \(afterTen.status)")
        }

        // Midnight is included and resets today's total to only post-midnight minutes.
        let atMidnight = snaps.first { abs($0.date.timeIntervalSince(midnight)) < 0.5 }
        #expect(atMidnight != nil)
        #expect(atMidnight?.todaySleepMinutes == 0)
        let afterMidnight = snaps.last { $0.date >= midnight.addingTimeInterval(5 * 60) }!
        #expect(afterMidnight.todaySleepMinutes == Int((afterMidnight.date.timeIntervalSince(midnight) / 60).rounded()))
    }

    @Test func nightWakingTransitionsAtTheWindowEnd() {
        let sleeps = SleepFixture.regularDays(before: Self.day, count: 14, wake: "04:30")
        let baby = Self.babyInput(sleeps: sleeps)
        let now = SleepFixture.at(Self.day, "05:00")
        let entries = SleepWidgetTimelineBuilder.buildTimeline(
            tracksSleep: true,
            babies: [baby],
            configuredBabyId: nil,
            selectedBabyId: baby.id,
            showsNapPrediction: true,
            now: now,
            zone: Self.stockholm
        )
        let snaps = Self.snapshots(from: entries)
        let first = snaps.first!
        if case .awake(_, let isNightWaking) = first.status {
            #expect(isNightWaking == true)
        } else {
            Issue.record("Expected night waking at 05:00, got \(first.status)")
        }
        let beforeSix = snaps.last { $0.date < SleepFixture.at(Self.day, "06:00") }!
        if case .awake(_, let isNightWaking) = beforeSix.status {
            #expect(isNightWaking == true)
        } else {
            Issue.record("Expected night waking before 06:00, got \(beforeSix.status)")
        }
        let afterSix = snaps.first { $0.date >= SleepFixture.at(Self.day, "06:00").addingTimeInterval(1) }!
        if case .awake(_, let isNightWaking) = afterSix.status {
            #expect(isNightWaking == false)
        } else {
            Issue.record("Expected daytime awake after 06:00, got \(afterSix.status)")
        }
    }

    @Test func twentyFourHourStalenessClearsPrediction() {
        let prev = try! AppTimeZone.addDays(-1, to: Self.day)
        let sleeps = [SleepFixture.sleep(prev, "12:00", "13:00")]
        let baby = Self.babyInput(sleeps: sleeps)
        let now = SleepFixture.at(Self.day, "12:30")
        let entries = SleepWidgetTimelineBuilder.buildTimeline(
            tracksSleep: true,
            babies: [baby],
            configuredBabyId: nil,
            selectedBabyId: baby.id,
            showsNapPrediction: true,
            now: now,
            zone: Self.stockholm
        )
        let snaps = Self.snapshots(from: entries)
        let before = snaps.first { $0.date == now }!
        #expect(before.noSleepSince != nil || before.window != nil)
        let after = snaps.first { $0.date >= SleepFixture.at(Self.day, "13:00").addingTimeInterval(2) }!
        #expect(after.window == nil)
        #expect(after.phase == nil)
        #expect(after.noSleepSince == nil)
    }

    @Test func showsNapPredictionOffKeepsStatusAndHidesWindow() {
        let sleeps =
            SleepFixture.regularDays(before: Self.day, count: 14) + [
                SleepFixture.sleep(Self.day, "09:00", "10:15")
            ]
        let baby = Self.babyInput(sleeps: sleeps)
        let now = SleepFixture.at(Self.day, "11:00")
        let entries = SleepWidgetTimelineBuilder.buildTimeline(
            tracksSleep: true,
            babies: [baby],
            configuredBabyId: nil,
            selectedBabyId: baby.id,
            showsNapPrediction: false,
            now: now,
            zone: Self.stockholm
        )
        let snap = Self.snapshots(from: entries).first!
        #expect(snap.showsNapPrediction == false)
        #expect(snap.target == nil)
        #expect(snap.window == nil)
        #expect(snap.phase == nil)
        #expect(snap.track == nil)
        #expect(snap.noSleepSince == nil)
        #expect(snap.todaySleepMinutes > 0)
        if case .awake(let since, _) = snap.status {
            #expect(since == SleepFixture.at(Self.day, "10:15"))
        } else {
            Issue.record("Expected awake status, got \(snap.status)")
        }
    }

    @Test func respectsExplicitTimeZoneOverDeviceZone() {
        // Build logs in New York time and run under TZ=Pacific/Auckland.
        let sleeps =
            SleepFixture.regularDays(before: Self.day, count: 14, in: Self.newYork) + [
                SleepFixture.sleep(Self.day, "09:00", "10:15", in: Self.newYork)
            ]
        let baby = Self.babyInput(sleeps: sleeps)
        let now = SleepFixture.at(Self.day, "23:00", in: Self.newYork)

        let nyEntries = SleepWidgetTimelineBuilder.buildTimeline(
            tracksSleep: true,
            babies: [baby],
            configuredBabyId: nil,
            selectedBabyId: baby.id,
            showsNapPrediction: true,
            now: now,
            zone: Self.newYork
        )
        let nySnap = Self.snapshots(from: nyEntries).first!
        #expect(nySnap.timeZone == Self.newYork)
        let nextDay = try! AppTimeZone.addDays(1, to: Self.day)
        let nyMidnight = SleepFixture.at(nextDay, "00:00", in: Self.newYork)
        #expect(nyEntries.contains { abs($0.date.timeIntervalSince(nyMidnight)) < 0.5 })

        // Stockholm is 6 hours ahead (05:00 next day), so midnight is NOT in the next 3 hours there.
        let sthlmEntries = SleepWidgetTimelineBuilder.buildTimeline(
            tracksSleep: true,
            babies: [baby],
            configuredBabyId: nil,
            selectedBabyId: baby.id,
            showsNapPrediction: true,
            now: now,
            zone: Self.stockholm
        )
        let sthlmSnap = Self.snapshots(from: sthlmEntries).first!
        #expect(sthlmSnap.timeZone == Self.stockholm)
    }

    @Test func timelineWithNoSleepLoggedIsNotYet() {
        let baby = Self.babyInput(sleeps: [])
        let now = SleepFixture.at(Self.day, "10:00")
        let entries = SleepWidgetTimelineBuilder.buildTimeline(
            tracksSleep: true,
            babies: [baby],
            configuredBabyId: nil,
            selectedBabyId: baby.id,
            showsNapPrediction: true,
            now: now,
            zone: Self.stockholm
        )
        let snap = Self.snapshots(from: entries).first!
        #expect(snap.status == .notYet)
        #expect(snap.window == nil)
        #expect(snap.todaySleepMinutes == 0)
    }
}
