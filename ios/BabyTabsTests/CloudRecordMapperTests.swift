import BabyTabsCore
import CloudKit
import Foundation
import SwiftData
import Testing

@testable import BabyTabs

@MainActor
struct CloudRecordMapperTests {
    private let zoneID = CKRecordZone.ID(zoneName: "household-test", ownerName: CKCurrentUserDefaultName)

    private func instant(_ iso: String) -> Date {
        try! Date(iso, strategy: .iso8601)
    }

    private func freshContext() throws -> ModelContext {
        ModelContext(try LocalModelContainer.make(inMemory: true))
    }

    @Test func householdRoundTripsPreferencesTombstoneAndZone() throws {
        let prefs = HouseholdPreferences(
            trackSleep: false, trackFeed: true, trackDiaper: false, trackVitaminD: true, trackDevelopment: false,
            vitaminDWarningEnabled: false, vitaminDWarningHour: 9)
        let id = UUID()
        let household = StoredHousehold(
            id: id,
            createdAt: instant("2026-07-01T10:00:00Z"),
            updatedAt: instant("2026-07-02T10:00:00Z"),
            deletedAt: instant("2026-07-03T10:00:00Z"),
            preferences: prefs,
            zoneScope: "private",
            zoneName: "household-\(id.uuidString.lowercased())"
        )

        let record = CloudRecordMapper.record(for: household)
        #expect(record.recordType == "Household")
        #expect(record.recordID.recordName == "household-\(id.uuidString.lowercased())")
        #expect(record.recordID.zoneID.zoneName == household.zoneName)

        let context = try freshContext()
        try CloudRecordMapper.apply(record, scope: .shared, to: context)
        let copy = try #require(try context.fetch(FetchDescriptor<StoredHousehold>()).first)
        #expect(copy.id == id)
        #expect(copy.preferences == prefs)
        #expect(copy.createdAt == household.createdAt)
        #expect(copy.updatedAt == household.updatedAt)
        #expect(copy.deletedAt == household.deletedAt)
        #expect(copy.zoneScope == "shared")
        #expect(copy.zoneName == household.zoneName)
        #expect(copy.ckSystemFields != nil)
    }

    @Test func babyRoundTripsEveryField() throws {
        let baby = StoredBaby(
            householdId: UUID(),
            name: "Ebba",
            birthDate: "2026-06-01",
            dueDate: "2026-06-10",
            avatarColor: AvatarColor.peach.rawValue,
            createdAt: instant("2026-06-02T08:00:00Z"),
            updatedAt: instant("2026-06-03T08:00:00Z")
        )
        let record = CloudRecordMapper.record(for: baby, zoneID: zoneID)
        #expect(record.recordType == "Baby")
        #expect(record.recordID.recordName == "baby-\(baby.id.uuidString.lowercased())")

        let context = try freshContext()
        try CloudRecordMapper.apply(record, scope: .private, to: context)
        let copy = try #require(try context.fetch(FetchDescriptor<StoredBaby>()).first)
        #expect(copy.id == baby.id)
        #expect(copy.householdId == baby.householdId)
        #expect(copy.name == "Ebba")
        #expect(copy.birthDate == "2026-06-01")
        #expect(copy.dueDate == "2026-06-10")
        #expect(copy.avatarColor == AvatarColor.peach.rawValue)
        #expect(copy.createdAt == baby.createdAt)
        #expect(copy.updatedAt == baby.updatedAt)
        #expect(copy.deletedAt == nil)
        #expect(copy.nightWindow == .default)
        #expect(record["nightWindowStartMinute"] == nil && record["nightWindowEndMinute"] == nil)
    }

    /// SWF-114 AC4: a custom window round-trips as two INT64 fields; resetting clears them.
    @Test func babyNightWindowRoundTripsAndResetClearsTheFields() throws {
        let baby = StoredBaby(householdId: UUID(), name: "Ebba", birthDate: "2026-06-01", avatarColor: "sage")
        baby.nightWindow = try #require(NightWindow(startMinute: 19 * 60, endMinute: 8 * 60))
        let record = CloudRecordMapper.record(for: baby, zoneID: zoneID)
        #expect(record["nightWindowStartMinute"] as? Int == 1140)
        #expect(record["nightWindowEndMinute"] as? Int == 480)

        let context = try freshContext()
        try CloudRecordMapper.apply(record, scope: .private, to: context)
        let copy = try #require(try context.fetch(FetchDescriptor<StoredBaby>()).first)
        #expect(copy.nightWindow == baby.nightWindow)

        baby.nightWindow = .default
        let reset = CloudRecordMapper.record(for: baby, zoneID: zoneID)
        #expect(reset["nightWindowStartMinute"] == nil && reset["nightWindowEndMinute"] == nil)
        try CloudRecordMapper.apply(reset, scope: .private, to: context)
        #expect(copy.nightWindowStartMinute == nil && copy.nightWindowEndMinute == nil)
    }

    /// SWF-114 edge: a partial or out-of-range remote pair still shows the baby, with the default window.
    @Test(arguments: [(1140, nil), (nil, 480), (720, 480), (1140, 23 * 60)] as [(Int?, Int?)])
    func corruptRemoteNightWindowFallsBackToTheDefault(start: Int?, end: Int?) throws {
        let baby = StoredBaby(householdId: UUID(), name: "Ebba", birthDate: "2026-06-01", avatarColor: "sage")
        let record = CloudRecordMapper.record(for: baby, zoneID: zoneID)
        record["nightWindowStartMinute"] = start
        record["nightWindowEndMinute"] = end
        let context = try freshContext()
        try CloudRecordMapper.apply(record, scope: .private, to: context)
        let copy = try #require(try context.fetch(FetchDescriptor<StoredBaby>()).first)
        #expect(copy.name == "Ebba")
        #expect(copy.nightWindow == .default)
        #expect(copy.nightWindowStartMinute == nil && copy.nightWindowEndMinute == nil)
    }

    @Test(arguments: ["sleep", "bottle", "breast", "diaper", "weight", "vitamind"])
    func eventRoundTripsEveryType(type: String) throws {
        let start = instant("2026-07-01T10:00:00Z")
        let segments = [
            BreastSegment(side: .left, startedAt: start, endedAt: start.addingTimeInterval(300)),
            BreastSegment(side: .right, startedAt: start.addingTimeInterval(300), endedAt: nil),
        ]
        let dataJSON =
            switch type {
            case "breast": LocalEventJSON.encode(BreastFeedPayload(segments: segments, recommendedStartSide: .left))
            case "bottle": LocalEventJSON.encode(BottleFeedPayload(amountMl: 120))
            case "diaper": LocalEventJSON.encode(DiaperPayload(pee: true, poop: false, size: .large))
            case "weight": LocalEventJSON.encode(WeightPayload(grams: 4200))
            case "vitamind": LocalEventJSON.encode(VitaminDPayload(drops: 5))
            default: "{}"
            }
        let event = StoredEvent(
            babyId: UUID(),
            type: type,
            startTime: start,
            endTime: type == "sleep" ? nil : start.addingTimeInterval(600),
            createdAt: start,
            updatedAt: start.addingTimeInterval(60),
            deletedAt: type == "diaper" ? start.addingTimeInterval(900) : nil,
            notes: "note for \(type)",
            loggedByName: "Alex",
            eventDate: type == "vitamind" ? "2026-07-01" : nil,
            dataJSON: dataJSON
        )

        let record = CloudRecordMapper.record(for: event, zoneID: zoneID)
        #expect(record.recordType == "BabyEvent")

        let context = try freshContext()
        try CloudRecordMapper.apply(record, scope: .private, to: context)
        let copy = try #require(try context.fetch(FetchDescriptor<StoredEvent>()).first)
        #expect(copy.id == event.id)
        #expect(copy.babyId == event.babyId)
        #expect(copy.type == type)
        #expect(copy.startTime == event.startTime)
        #expect(copy.endTime == event.endTime)
        #expect(copy.createdAt == event.createdAt)
        #expect(copy.updatedAt == event.updatedAt)
        #expect(copy.deletedAt == event.deletedAt)
        #expect(copy.notes == event.notes)
        #expect(copy.loggedByName == "Alex")
        #expect(copy.eventDate == event.eventDate)
        #expect(copy.dataJSON == dataJSON)
        if type == "breast" {
            #expect(LocalEventJSON.decode(BreastFeedPayload.self, from: copy.dataJSON)?.segments == segments)
        }
    }

    @Test func leapMarkRoundTripsWithDeterministicName() throws {
        let mark = StoredLeapMark(
            babyId: UUID(), leapNumber: 4, mark: LeapMark.completed.rawValue, markedAt: instant("2026-07-01T10:00:00Z"),
            markedByName: "Sam", updatedAt: instant("2026-07-01T10:00:00Z"))
        let record = CloudRecordMapper.record(for: mark, zoneID: zoneID)
        #expect(record.recordType == "BabyLeapMark")
        #expect(record.recordID.recordName == "leap-\(mark.babyId.uuidString.lowercased())-4")

        let context = try freshContext()
        try CloudRecordMapper.apply(record, scope: .private, to: context)
        let copy = try #require(try context.fetch(FetchDescriptor<StoredLeapMark>()).first)
        #expect(copy.babyId == mark.babyId)
        #expect(copy.leapNumber == 4)
        #expect(copy.mark == LeapMark.completed.rawValue)
        #expect(copy.markedAt == mark.markedAt)
        #expect(copy.markedByName == "Sam")
        #expect(copy.updatedAt == mark.updatedAt)
    }

    @Test func vitaminDAndLeapNamesAreDeterministicAcrossDevices() {
        let babyId = UUID()
        // Two devices log offline: different local UUIDs, same baby and Stockholm day.
        let deviceA = StoredEvent(
            babyId: babyId, type: "vitamind", startTime: instant("2026-07-01T06:00:00Z"), eventDate: "2026-07-01")
        let deviceB = StoredEvent(babyId: babyId, type: "vitamind", startTime: instant("2026-07-01T20:00:00Z"))
        let nameA = CloudRecordMapper.recordName(for: deviceA)
        #expect(nameA == "vitamind-\(babyId.uuidString.lowercased())-2026-07-01")
        #expect(nameA == CloudRecordMapper.recordName(for: deviceB))

        let sleep = StoredEvent(babyId: babyId, type: "sleep", startTime: .now)
        #expect(CloudRecordMapper.recordName(for: sleep) == "event-\(sleep.id.uuidString.lowercased())")

        let markA = StoredLeapMark(babyId: babyId, leapNumber: 2, mark: "completed")
        let markB = StoredLeapMark(babyId: babyId, leapNumber: 2, mark: "skipped")
        #expect(
            CloudRecordMapper.record(for: markA, zoneID: zoneID).recordID
                == CloudRecordMapper.record(for: markB, zoneID: zoneID).recordID)
    }

    @Test func applyingTheSameRecordTwiceUpdatesInsteadOfDuplicating() throws {
        let babyId = UUID()
        let first = StoredEvent(
            babyId: babyId, type: "vitamind", startTime: instant("2026-07-01T06:00:00Z"), eventDate: "2026-07-01")
        let second = StoredEvent(
            babyId: babyId, type: "vitamind", startTime: instant("2026-07-01T07:00:00Z"), eventDate: "2026-07-01")
        let context = try freshContext()
        try CloudRecordMapper.apply(CloudRecordMapper.record(for: first, zoneID: zoneID), scope: .private, to: context)
        try CloudRecordMapper.apply(CloudRecordMapper.record(for: second, zoneID: zoneID), scope: .private, to: context)
        let events = try context.fetch(FetchDescriptor<StoredEvent>())
        #expect(events.count == 1)
        #expect(events.first?.startTime == second.startTime)
    }

    @Test func applyingTheSameEventRecordTwiceBeforeSavingUpdatesIt() throws {
        let sleep = StoredEvent(babyId: UUID(), type: "sleep", startTime: instant("2026-07-01T06:00:00Z"))
        let context = try freshContext()
        try CloudRecordMapper.apply(CloudRecordMapper.record(for: sleep, zoneID: zoneID), scope: .private, to: context)
        sleep.endTime = instant("2026-07-01T07:00:00Z")
        try CloudRecordMapper.apply(CloudRecordMapper.record(for: sleep, zoneID: zoneID), scope: .private, to: context)
        let events = try context.fetch(FetchDescriptor<StoredEvent>())
        #expect(events.count == 1)
        #expect(events.first?.endTime == sleep.endTime)
    }

    @Test func systemFieldsArchiveRestoresRecordIdentity() throws {
        let baby = StoredBaby(householdId: UUID(), name: "Ebba", birthDate: "2026-06-01", avatarColor: "sage")
        let original = CloudRecordMapper.record(for: baby, zoneID: zoneID)
        baby.ckSystemFields = CloudRecordMapper.systemFields(of: original)
        baby.name = "Ebba Renamed"

        let rebuilt = CloudRecordMapper.record(for: baby, zoneID: zoneID)
        #expect(rebuilt.recordID == original.recordID)
        #expect(rebuilt["name"] as? String == "Ebba Renamed")

        // Corrupt archives fall back to a fresh record with the same deterministic ID.
        baby.ckSystemFields = Data([0xde, 0xad])
        #expect(CloudRecordMapper.record(for: baby, zoneID: zoneID).recordID == original.recordID)
    }
}
