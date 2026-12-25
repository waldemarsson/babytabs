import BabyTabsCore
import Foundation
import SwiftData
import Testing

@testable import BabyTabs

private func instant(_ iso: String) -> Date {
    try! Date(iso, strategy: .iso8601)
}

@MainActor
struct LocalStoreWritesTests {
    private final class MutableClock {
        var now: Date
        init(_ now: Date) { self.now = now }
    }

    private func makeStore(now: Date = instant("2026-07-15T10:00:00Z"), caregiver: String? = "Martin") throws -> (
        store: LocalStore, clock: MutableClock
    ) {
        let clock = MutableClock(now)
        let container = try LocalModelContainer.make(inMemory: true)
        let store = LocalStore(container: container, caregiverName: { caregiver }, now: { clock.now })
        return (store, clock)
    }

    @Test func householdAndBabyCRUDValidationsAndCascadeTombstones() throws {
        let (store, _) = try makeStore(now: instant("2026-07-15T10:00:00Z"))

        let household = try store.createHousehold()
        #expect(household.preferences == .default)
        #expect(throws: LocalStoreError.conflict(.householdAlreadyExists)) {
            try store.createHousehold()
        }

        // Invalid warning hour rejected
        var badPrefs = HouseholdPreferences.default
        badPrefs.vitaminDWarningHour = 24
        #expect(throws: LocalStoreError.self) {
            try store.updatePreferences(badPrefs)
        }

        // Valid preferences update (toggling everything off)
        let allOff = HouseholdPreferences(
            trackSleep: false, trackFeed: false, trackDiaper: false,
            trackVitaminD: false, trackDevelopment: false,
            vitaminDWarningEnabled: false, vitaminDWarningHour: 0
        )
        let updatedHousehold = try store.updatePreferences(allOff)
        #expect(updatedHousehold.preferences == allOff)

        // Baby validations: blank name, future birthDate, dueDate > 60d from birthDate
        #expect(throws: LocalStoreError.self) {
            try store.addBaby(name: "  ", birthDate: "2026-06-01", dueDate: nil, avatarColor: .sage)
        }
        #expect(throws: LocalStoreError.self) {
            try store.addBaby(name: "Astrid", birthDate: "2026-07-16", dueDate: nil, avatarColor: .sage)
        }
        #expect(throws: LocalStoreError.self) {
            // 61 days
            try store.addBaby(name: "Astrid", birthDate: "2026-06-01", dueDate: "2026-08-01", avatarColor: .sage)
        }

        // Post-term baby (dueDate 60 days before birthDate) is valid
        let baby = try store.addBaby(
            name: "  Astrid  ", birthDate: "2026-06-01", dueDate: "2026-04-02", avatarColor: .sage)
        #expect(baby.name == "Astrid")
        #expect(baby.dueDate == "2026-04-02")

        // Whole-replace update clears dueDate when nil
        let updatedBaby = try store.updateBaby(
            id: baby.id, name: "Sigrid", birthDate: "2026-06-01", dueDate: nil, avatarColor: .peach)
        #expect(updatedBaby.name == "Sigrid")
        #expect(updatedBaby.dueDate == nil)
        #expect(updatedBaby.avatarColor == .peach)

        // Tracking preferences toggled off are presentation-only: writes still succeed
        let dose = try store.logVitaminD(babyId: baby.id)
        #expect(dose.detail == .vitaminD(drops: 5))
        _ = try store.setLeapMark(babyId: baby.id, leapNumber: 1, mark: .inProgress)

        // Delete household cascades tombstones to babies, events, and leap marks
        try store.deleteHousehold()
        #expect(try store.household() == nil)
        #expect(throws: LocalStoreError.self) { try store.baby(id: baby.id) }

        let allEvents = try store.context.fetch(FetchDescriptor<StoredEvent>())
        let allLeaps = try store.context.fetch(FetchDescriptor<StoredLeapMark>())
        #expect(allEvents.allSatisfy { $0.deletedAt != nil })
        #expect(allLeaps.allSatisfy { $0.deletedAt != nil })
    }

    /// SWF-114 AC4: the night window survives a relaunch, resetting stores nil, and a corrupt row reads as the default.
    @Test func nightWindowPersistsAcrossRelaunchAndResetsToNil() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "nightwindow-\(UUID().uuidString).store")
        defer { try? FileManager.default.removeItem(at: url) }
        let early = try #require(NightWindow(startMinute: 19 * 60, endMinute: 8 * 60))
        let now = instant("2026-07-15T10:00:00Z")
        let babyId: UUID
        do {
            let store = LocalStore(
                container: try LocalModelContainer.make(url: url), caregiverName: { "A" }, now: { now })
            _ = try store.createHousehold()
            let added = try store.addBaby(name: "Astrid", birthDate: "2026-06-01", avatarColor: .sage)
            #expect(added.nightWindow == .default)
            #expect(try store.requireBaby(id: added.id).nightWindowStartMinute == nil)
            babyId = added.id
            let updated = try store.updateBaby(
                id: babyId, name: "Astrid", birthDate: "2026-06-01", dueDate: nil, avatarColor: .sage,
                nightWindow: early)
            #expect(updated.nightWindow == early)
        }
        let relaunched = LocalStore(
            container: try LocalModelContainer.make(url: url), caregiverName: { "A" }, now: { now })
        #expect(try relaunched.baby(id: babyId).nightWindow == early)
        #expect(try relaunched.household()?.babies.first?.nightWindow == early)

        _ = try relaunched.updateBaby(
            id: babyId, name: "Astrid", birthDate: "2026-06-01", dueDate: nil, avatarColor: .sage, nightWindow: .default
        )
        let stored = try relaunched.requireBaby(id: babyId)
        #expect(stored.nightWindowStartMinute == nil && stored.nightWindowEndMinute == nil)

        // Out-of-range or half-written values never reach a screen: they read as 22:00–06:00.
        stored.nightWindowStartMinute = 12 * 60
        stored.nightWindowEndMinute = 8 * 60
        #expect(try relaunched.baby(id: babyId).nightWindow == .default)
        stored.nightWindowStartMinute = 19 * 60
        stored.nightWindowEndMinute = nil
        #expect(try relaunched.baby(id: babyId).nightWindow == .default)
    }

    @Test func sleepStateMachineEnforcesSingleActiveSleep() throws {
        let (store, clock) = try makeStore(now: instant("2026-07-15T10:00:00Z"))
        _ = try store.createHousehold()
        let baby = try store.addBaby(name: "Astrid", birthDate: "2026-06-01", avatarColor: .sage)

        let started = try store.startSleep(babyId: baby.id)
        let eventId = try #require(UUID(uuidString: started.id))
        #expect(started.endTime == nil)
        #expect(started.loggedByName == "Martin")

        #expect(throws: LocalStoreError.conflict(.activeSleepExists)) {
            try store.startSleep(babyId: baby.id)
        }

        // Active sleep cannot patch endTime
        #expect(throws: LocalStoreError.self) {
            try store.editEvent(eventId: eventId, patch: EventEditPatch(endTime: instant("2026-07-15T10:30:00Z")))
        }

        clock.now = instant("2026-07-15T11:00:00Z")
        let stopped = try store.stopSleep(eventId: eventId)
        #expect(stopped.endTime == clock.now)
        #expect(stopped.detail == .sleep(durationMinutes: 60, isActive: false))

        #expect(throws: LocalStoreError.conflict(.sleepAlreadyStopped)) {
            try store.stopSleep(eventId: eventId)
        }

        // Can start a new sleep now
        let second = try store.startSleep(babyId: baby.id)
        #expect(second.endTime == nil)
    }

    /// SWF-71 AC4: the night/nap call lives in the sleep's dataJSON, is read back everywhere, survives
    /// Stop and edits that don't touch it, and is rejected on other kinds.
    @Test func sleepKindIsStoredInDataJSONAndKeptOnStop() throws {
        let (store, clock) = try makeStore(now: instant("2026-07-15T17:00:00Z"))
        _ = try store.createHousehold()
        let baby = try store.addBaby(name: "Astrid", birthDate: "2026-06-01", avatarColor: .sage)
        let started = try store.startSleep(babyId: baby.id)
        #expect(started.sleepKind == nil)
        let id = try #require(UUID(uuidString: started.id))

        let marked = try store.editEvent(eventId: id, patch: EventEditPatch(sleepKind: .night))
        #expect(marked.sleepKind == .night)
        #expect(try store.sleepIntervalsForPrediction(babyId: baby.id, asOf: clock.now).last?.kind == .night)

        clock.now = instant("2026-07-15T19:00:00Z")
        let stopped = try store.stopSleep(eventId: id)
        #expect(stopped.sleepKind == .night)
        _ = try store.editEvent(eventId: id, patch: EventEditPatch(notes: "Early night"))
        #expect(try store.events(babyId: baby.id, date: "2026-07-15").first?.sleepKind == .night)
        #expect(
            try store.sleepIntervals(babyId: baby.id, startDate: "2026-07-15", endDate: "2026-07-15").last?.kind
                == .night)

        _ = try store.editEvent(eventId: id, patch: EventEditPatch(sleepKind: .nap))
        #expect(try store.events(babyId: baby.id, date: "2026-07-15").first?.sleepKind == .nap)

        let bottle = try store.logBottle(babyId: baby.id, amountMl: 60, notes: nil)
        #expect(throws: LocalStoreError.self) {
            try store.editEvent(
                eventId: try #require(UUID(uuidString: bottle.id)), patch: EventEditPatch(sleepKind: .nap))
        }
    }

    /// AC1: one finished sleep with its note, which survives a fetch.
    @Test func logCompletedSleepInsertsOneFinishedSleepWithNotes() throws {
        let (store, _) = try makeStore(now: instant("2026-07-15T12:00:00Z"))
        _ = try store.createHousehold()
        let baby = try store.addBaby(name: "Astrid", birthDate: "2026-06-01", avatarColor: .sage)

        let saved = try store.logCompletedSleep(
            babyId: baby.id, startTime: instant("2026-07-15T10:10:00Z"), endTime: instant("2026-07-15T10:40:00Z"),
            notes: "In the pram")
        #expect(saved.detail == .sleep(durationMinutes: 30, isActive: false))
        let events = try store.events(babyId: baby.id, date: "2026-07-15")
        #expect(events.count == 1)
        #expect(events.first?.id == saved.id && events.first?.notes == "In the pram")
        #expect(events.first?.endTime == instant("2026-07-15T10:40:00Z"))
    }

    /// AC2: each rule rejects with nothing written; touching end-to-start is allowed.
    @Test func logCompletedSleepRejectsInvalidSleeps() throws {
        let (store, _) = try makeStore(now: instant("2026-07-15T12:00:00Z"))
        _ = try store.createHousehold()
        let baby = try store.addBaby(name: "Astrid", birthDate: "2026-06-01", avatarColor: .sage)
        let other = try store.addBaby(name: "Elsa", birthDate: "2026-06-01", avatarColor: .sage)
        _ = try store.logCompletedSleep(
            babyId: baby.id, startTime: instant("2026-07-15T08:00:00Z"), endTime: instant("2026-07-15T09:00:00Z"),
            notes: nil)
        let log = { (from: String, to: String) throws -> EventResponse in
            try store.logCompletedSleep(
                babyId: baby.id, startTime: instant(from), endTime: instant(to), notes: nil)
        }
        let cases: [(String, String, FlowError)] = [
            ("2026-07-15T10:40:00Z", "2026-07-15T10:40:00Z", .endBeforeStart),
            ("2026-07-15T10:40:00Z", "2026-07-15T10:10:00Z", .endBeforeStart),
            ("2026-07-15T11:40:00Z", "2026-07-15T12:10:00Z", .endInFuture),
            ("2026-05-31T20:00:00Z", "2026-05-31T21:00:00Z", .startBeforeBirth),
            ("2026-07-14T06:00:00Z", "2026-07-15T06:01:00Z", .sleepTooLong),
            ("2026-07-15T08:59:00Z", "2026-07-15T09:30:00Z", .sleepOverlaps),
            ("2026-07-15T07:30:00Z", "2026-07-15T10:00:00Z", .sleepOverlaps),
        ]
        for (from, to, expected) in cases {
            var mapped: FlowError?
            do { _ = try log(from, to) } catch { mapped = FlowError.logCompletedSleep(error) }
            #expect(mapped == expected, "\(from)–\(to)")
        }
        #expect(try store.events(babyId: baby.id, date: "2026-07-15").count == 1)
        #expect(try store.events(babyId: baby.id, date: "2026-05-31").isEmpty)

        // A running sleep blocks a past sleep that reaches into it.
        _ = try store.startSleep(babyId: baby.id, startTime: instant("2026-07-15T11:30:00Z"))
        var running: FlowError?
        do { _ = try log("2026-07-15T11:00:00Z", "2026-07-15T11:45:00Z") } catch {
            running = FlowError.logCompletedSleep(error)
        }
        #expect(running == .sleepOverlaps)

        // Touching end-to-start, and another baby's overlapping sleep, are fine.
        _ = try log("2026-07-15T09:00:00Z", "2026-07-15T09:30:00Z")
        _ = try store.logCompletedSleep(
            babyId: other.id, startTime: instant("2026-07-15T08:15:00Z"), endTime: instant("2026-07-15T08:45:00Z"),
            notes: nil)
    }

    /// AC3: a backdated start, validated like the start editor.
    @Test func startSleepAcceptsABackdatedStart() throws {
        let (store, _) = try makeStore(now: instant("2026-07-15T12:00:00Z"))
        _ = try store.createHousehold()
        let baby = try store.addBaby(name: "Astrid", birthDate: "2026-06-01", avatarColor: .sage)
        #expect(throws: LocalStoreError.self) {
            try store.startSleep(babyId: baby.id, startTime: instant("2026-07-15T12:05:00Z"))
        }
        let started = try store.startSleep(babyId: baby.id, startTime: instant("2026-07-15T11:50:00Z"))
        #expect(started.startTime == instant("2026-07-15T11:50:00Z") && started.endTime == nil)
    }

    @Test func breastfeedStateMachineSwitchPauseResumeFinishShrinkAndLatestOnlyRule() throws {
        let (store, clock) = try makeStore(now: instant("2026-07-15T10:00:00Z"))
        _ = try store.createHousehold()
        let baby = try store.addBaby(name: "Astrid", birthDate: "2026-06-01", avatarColor: .sage)

        // Start left at 10:00
        let s1 = try store.startBreast(babyId: baby.id, side: .left)
        let eventId = try #require(UUID(uuidString: s1.eventId))
        #expect(s1.isActive == true)
        #expect(s1.currentSide == .left)
        #expect(s1.isPaused == false)

        // Starting another while latest is active conflicts
        #expect(throws: LocalStoreError.conflict(.activeBreastfeedExists)) {
            try store.startBreast(babyId: baby.id, side: .right)
        }

        // Switch at 10:10 -> left 10m closed, right open
        clock.now = instant("2026-07-15T10:10:00Z")
        let s2 = try store.switchBreast(eventId: eventId)
        #expect(s2.leftMinutes == 10)
        #expect(s2.currentSide == .right)
        #expect(s2.currentSideStartedAt == clock.now)

        // Pause at 10:15 -> right 5m closed, paused
        clock.now = instant("2026-07-15T10:15:00Z")
        let s3 = try store.pauseBreast(eventId: eventId)
        #expect(s3.leftMinutes == 10)
        #expect(s3.rightMinutes == 5)
        #expect(s3.isPaused == true)
        #expect(s3.currentSideStartedAt == nil)

        // Pausing again conflicts; switching while paused conflicts
        #expect(throws: LocalStoreError.conflict(.breastfeedAlreadyPaused)) {
            try store.pauseBreast(eventId: eventId)
        }
        #expect(throws: LocalStoreError.conflict(.breastfeedNoActiveSegment)) {
            try store.switchBreast(eventId: eventId)
        }

        // Resume at 10:20 -> opens right again
        clock.now = instant("2026-07-15T10:20:00Z")
        let s4 = try store.resumeBreast(eventId: eventId)
        #expect(s4.isPaused == false)
        #expect(s4.currentSide == .right)
        #expect(s4.currentSideStartedAt == clock.now)

        // Pause at 10:25, then finish at 10:40 -> endTime MUST shrink to 10:25, never 10:40!
        clock.now = instant("2026-07-15T10:25:00Z")
        _ = try store.pauseBreast(eventId: eventId)
        clock.now = instant("2026-07-15T10:40:00Z")
        let finished = try store.finishBreast(eventId: eventId)
        #expect(finished.startTime == instant("2026-07-15T10:00:00Z"))
        #expect(finished.endTime == instant("2026-07-15T10:25:00Z"))
        #expect(finished.detail == .breastfeed(durationMinutes: 20, leftMinutes: 10, rightMinutes: 10, isActive: false))

        // Superseded older unfinished breastfeed does NOT block startBreast
        store.context.insert(
            StoredEvent(
                babyId: baby.id,
                type: "breast",
                startTime: instant("2026-07-14T08:00:00Z"),
                endTime: nil,
                dataJSON: LocalEventJSON.encode(
                    BreastFeedPayload(segments: [
                        BreastSegment(side: .left, startedAt: instant("2026-07-14T08:00:00Z"), endedAt: nil)
                    ]))
            ))
        try store.context.save()

        clock.now = instant("2026-07-15T12:00:00Z")
        let next = try store.startBreast(babyId: baby.id, side: .right)
        #expect(next.isActive == true)
    }

    @Test func resumeBreastOnChosenSideKeepsBankedMinutes() throws {
        let (store, clock) = try makeStore(now: instant("2026-07-15T10:00:00Z"))
        _ = try store.createHousehold()
        let baby = try store.addBaby(name: "Astrid", birthDate: "2026-06-01", avatarColor: .sage)
        let eventId = try #require(UUID(uuidString: try store.startBreast(babyId: baby.id, side: .left).eventId))

        // Paused on Left after 10 min; resume on Right at 10:12.
        clock.now = instant("2026-07-15T10:10:00Z")
        _ = try store.pauseBreast(eventId: eventId)
        clock.now = instant("2026-07-15T10:12:00Z")
        let other = try store.resumeBreast(eventId: eventId, side: .right)
        #expect(other.isPaused == false)
        #expect(other.currentSide == .right)
        #expect(other.currentSideStartedAt == clock.now)
        #expect(other.leftMinutes == 10)
        #expect(other.rightMinutes == 0)

        // Resuming while running conflicts, whatever the side.
        #expect(throws: LocalStoreError.conflict(.breastfeedNotPaused)) {
            try store.resumeBreast(eventId: eventId, side: .left)
        }

        // Paused on Right after 5 min; choosing the same side continues it.
        clock.now = instant("2026-07-15T10:17:00Z")
        _ = try store.pauseBreast(eventId: eventId)
        clock.now = instant("2026-07-15T10:20:00Z")
        let same = try store.resumeBreast(eventId: eventId, side: .right)
        #expect(same.currentSide == .right)
        #expect(same.leftMinutes == 10)
        #expect(same.rightMinutes == 5)
    }

    @Test func vitaminDOnePerStockholmDayAndRelogAfterSoftDelete() throws {
        let (store, clock) = try makeStore(now: instant("2026-07-15T10:00:00Z"))
        _ = try store.createHousehold()
        let baby = try store.addBaby(name: "Astrid", birthDate: "2026-06-01", avatarColor: .sage)

        let first = try store.logVitaminD(babyId: baby.id)
        let firstId = try #require(UUID(uuidString: first.id))
        #expect(first.detail == .vitaminD(drops: 5))

        // Duplicate same Stockholm day conflicts
        #expect(throws: LocalStoreError.conflict(.vitaminDAlreadyLogged)) {
            try store.logVitaminD(babyId: baby.id)
        }

        // Soft-deleting frees the day for a fresh dose
        try store.deleteEvent(eventId: firstId)
        clock.now = instant("2026-07-15T11:00:00Z")
        let relogged = try store.logVitaminD(babyId: baby.id)
        #expect(relogged.id != first.id)
    }

    @Test func weightAddEditDeleteAndValidationBounds() throws {
        let (store, _) = try makeStore(now: instant("2026-07-15T10:00:00Z"))
        _ = try store.createHousehold()
        let baby = try store.addBaby(name: "Astrid", birthDate: "2026-06-01", avatarColor: .sage)

        // Out-of-bounds grams & dates rejected
        #expect(throws: LocalStoreError.self) {
            try store.logWeight(babyId: baby.id, measuredOn: "2026-07-15", grams: 199)
        }
        #expect(throws: LocalStoreError.self) {
            try store.logWeight(babyId: baby.id, measuredOn: "2026-07-15", grams: 30_001)
        }
        #expect(throws: LocalStoreError.self) {
            try store.logWeight(babyId: baby.id, measuredOn: "2026-05-31", grams: 3500)
        }
        #expect(throws: LocalStoreError.self) {
            try store.logWeight(babyId: baby.id, measuredOn: "2026-07-16", grams: 3500)
        }

        let w1 = try store.logWeight(babyId: baby.id, measuredOn: "2026-07-10", grams: 4200, notes: "Morning")
        let w2 = try store.logWeight(babyId: baby.id, measuredOn: "2026-06-15", grams: 3600)
        // Oldest-first ordering
        let list = try store.weights(babyId: baby.id)
        #expect(list.map(\.id) == [w2.id, w1.id])

        // Edit weight (including clearing notes with "")
        let w1Id = try #require(UUID(uuidString: w1.id))
        let edited = try store.editWeight(eventId: w1Id, measuredOn: "2026-07-12", grams: 4350, notes: "")
        #expect(edited.measuredOn == "2026-07-12")
        #expect(edited.grams == 4350)
        #expect(edited.notes == nil)

        // Delete weight (soft-delete)
        try store.deleteWeight(eventId: w1Id)
        #expect(try store.weights(babyId: baby.id).map(\.id) == [w2.id])
    }

    /// SWF-172 AC3: now and the birth date are in, one minute later and the day before are out, when
    /// logging and when editing. A rejected time leaves the rest of the edit unsaved.
    @Test func bottleAndDiaperTimesStayBetweenBirthDateAndNow() throws {
        let now = instant("2026-07-15T10:00:00Z")
        let (store, _) = try makeStore(now: now)
        _ = try store.createHousehold()
        let baby = try store.addBaby(name: "Astrid", birthDate: "2026-06-01", avatarColor: .sage)
        let birth = try AppTimeZone.dayRange("2026-06-01").start
        let future = LocalStoreError.validation(field: "time", message: "time must not be in the future.")
        let before = LocalStoreError.validation(field: "time", message: "time must not be before the birth date.")

        let bottle = try #require(UUID(uuidString: store.logBottle(babyId: baby.id, amountMl: 90).id))
        let diaper = try #require(
            UUID(uuidString: store.logDiaper(babyId: baby.id, pee: true, poop: false, size: .small).id))
        let writes: [(Date) throws -> EventResponse] = [
            { try store.logBottle(babyId: baby.id, amountMl: 90, fedAt: $0) },
            { try store.logDiaper(babyId: baby.id, pee: true, poop: false, size: .small, changedAt: $0) },
            { try store.editEvent(eventId: bottle, patch: EventEditPatch(startTime: $0)) },
            { try store.editEvent(eventId: diaper, patch: EventEditPatch(startTime: $0)) },
        ]
        for write in writes {
            for allowed in [now, birth] {
                let saved = try write(allowed)
                #expect(saved.startTime == allowed && saved.endTime == allowed)
            }
            #expect(throws: future) { try write(now.addingTimeInterval(60)) }
            #expect(throws: before) { try write(birth.addingTimeInterval(-60)) }
            #expect(throws: before) { try write(birth.addingTimeInterval(-86_400)) }
        }

        #expect(throws: future) {
            try store.editEvent(
                eventId: bottle, patch: EventEditPatch(startTime: now.addingTimeInterval(60), amountMl: 120))
        }
        let kept = try store.editEvent(eventId: bottle, patch: EventEditPatch(notes: "Warm"))
        #expect(kept.detail == .bottle(amountMl: 90) && kept.startTime == birth)
    }

    /// An imported event from before the birth date can still get a note or an amount.
    @Test func eventBeforeTheBirthDateKeepsItsOtherFieldsEditable() throws {
        let (store, _) = try makeStore(now: instant("2026-07-15T10:00:00Z"))
        _ = try store.createHousehold()
        let baby = try store.addBaby(name: "Astrid", birthDate: "2026-06-01", avatarColor: .sage)
        let at = instant("2026-05-20T10:00:00Z")
        let imported = StoredEvent(
            babyId: baby.id, type: LocalEventType.bottle.rawValue, startTime: at, endTime: at, createdAt: at,
            updatedAt: at, dataJSON: LocalEventJSON.encode(BottleFeedPayload(amountMl: 60)))
        store.context.insert(imported)
        try store.context.save()
        let edited = try store.editEvent(eventId: imported.id, patch: EventEditPatch(notes: "Old", amountMl: 90))
        #expect(edited.detail == .bottle(amountMl: 90) && edited.notes == "Old" && edited.startTime == at)
    }

    @Test func bottleDiaperEventPatchAndLeapMarkRules() throws {
        let (store, _) = try makeStore(now: instant("2026-07-15T10:00:00Z"))
        _ = try store.createHousehold()
        let baby = try store.addBaby(name: "Astrid", birthDate: "2026-06-01", avatarColor: .sage)

        // Bottle validation
        #expect(throws: LocalStoreError.self) { try store.logBottle(babyId: baby.id, amountMl: 0) }
        let bottle = try store.logBottle(babyId: baby.id, amountMl: 90, notes: "Warm")
        let bottleId = try #require(UUID(uuidString: bottle.id))
        let editedBottle = try store.editEvent(eventId: bottleId, patch: EventEditPatch(notes: "", amountMl: 120))
        #expect(editedBottle.detail == .bottle(amountMl: 120))
        #expect(editedBottle.notes == nil)
        // Illegal field for bottle: its end follows its start
        #expect(throws: LocalStoreError.self) {
            try store.editEvent(eventId: bottleId, patch: EventEditPatch(endTime: instant("2026-07-15T09:00:00Z")))
        }

        // Diaper validation: size required when pee||poop, forbidden when empty
        #expect(throws: LocalStoreError.self) {
            try store.logDiaper(babyId: baby.id, pee: true, poop: false, size: nil)
        }
        #expect(throws: LocalStoreError.self) {
            try store.logDiaper(babyId: baby.id, pee: false, poop: false, size: .small)
        }
        let emptyDiaper = try store.logDiaper(babyId: baby.id, pee: false, poop: false, size: nil)
        #expect(emptyDiaper.detail == .diaper(.empty, size: nil))

        // Breastfeed segment edit validation & boundary re-derivation
        let bf = try store.startBreast(babyId: baby.id, side: .left)
        let bfId = try #require(UUID(uuidString: bf.eventId))
        _ = try store.finishBreast(eventId: bfId)
        let newSegs = [
            BreastSegment(
                side: .left, startedAt: instant("2026-07-15T08:00:00Z"), endedAt: instant("2026-07-15T08:12:00Z")),
            BreastSegment(
                side: .right, startedAt: instant("2026-07-15T08:15:00Z"), endedAt: instant("2026-07-15T08:25:00Z")),
        ]
        let editedBf = try store.editEvent(eventId: bfId, patch: EventEditPatch(segments: newSegs))
        #expect(editedBf.startTime == instant("2026-07-15T08:00:00Z"))
        #expect(editedBf.endTime == instant("2026-07-15T08:25:00Z"))
        #expect(editedBf.detail == .breastfeed(durationMinutes: 22, leftMinutes: 12, rightMinutes: 10, isActive: false))
        // Empty segments rejected
        #expect(throws: LocalStoreError.self) {
            try store.editEvent(eventId: bfId, patch: EventEditPatch(segments: []))
        }
        // Out-of-bounds segment date (before birthDate) rejected
        #expect(throws: LocalStoreError.self) {
            try store.editEvent(
                eventId: bfId,
                patch: EventEditPatch(segments: [
                    BreastSegment(
                        side: .left, startedAt: instant("2026-05-01T08:00:00Z"),
                        endedAt: instant("2026-05-01T08:10:00Z"))
                ]))
        }

        // Leap marks: bounds 1...10, upsert, ordered list, idempotent clear
        #expect(throws: LocalStoreError.self) {
            try store.setLeapMark(babyId: baby.id, leapNumber: 0, mark: .inProgress)
        }
        #expect(throws: LocalStoreError.self) {
            try store.setLeapMark(babyId: baby.id, leapNumber: 11, mark: .completed)
        }
        _ = try store.setLeapMark(babyId: baby.id, leapNumber: 3, mark: .inProgress)
        _ = try store.setLeapMark(babyId: baby.id, leapNumber: 1, mark: .completed)
        _ = try store.setLeapMark(babyId: baby.id, leapNumber: 3, mark: .completed)
        let marks = try store.leapMarks(babyId: baby.id)
        #expect(marks.map(\.leapNumber) == [1, 3])
        #expect(marks[1].mark == .completed)
        #expect(marks[1].markedByName == "Martin")
        #expect(try store.clearLeapMark(babyId: baby.id, leapNumber: 3) == true)
        #expect(try store.clearLeapMark(babyId: baby.id, leapNumber: 3) == false)
        #expect(try store.leapMarks(babyId: baby.id).map(\.leapNumber) == [1])
    }
}
