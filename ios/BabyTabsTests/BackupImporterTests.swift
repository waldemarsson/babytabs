import BabyTabsCore
import Foundation
import SwiftData
import Testing

@testable import BabyTabs

private func instant(_ iso: String) -> Date {
    try! Date(iso, strategy: .iso8601)
}

/// `Fixtures/sample-backup.json` is `scripts/export-nas-sqlite.py`'s output for the sample database in
/// `scripts/test_export_nas_sqlite.py`; that test fails when the two drift apart.
private func fixtureData() throws -> Data {
    let url = try #require(Bundle(for: FixtureToken.self).url(forResource: "sample-backup", withExtension: "json"))
    return try Data(contentsOf: url)
}

private final class FixtureToken {}

private let juniper = UUID(uuidString: "6f1d2c3b-0000-4000-8000-0000000000b1")!
private let rowan = UUID(uuidString: "6f1d2c3b-0000-4000-8000-0000000000b2")!
private let exportedNow = instant("2026-12-07T20:00:00Z")

@MainActor
private func counts(_ store: LocalStore) throws -> (babies: Int, events: Int, marks: Int) {
    (
        try store.context.fetch(FetchDescriptor<StoredBaby>()).count,
        try store.context.fetch(FetchDescriptor<StoredEvent>()).count,
        try store.context.fetch(FetchDescriptor<StoredLeapMark>()).count
    )
}

/// AC2: the script's JSON round-trips into the local store.
@MainActor
struct BackupImportRoundTripTests {
    @Test func previewCountsEverythingBeforeWriting() throws {
        let env = try LocalTestEnv(now: { exportedNow })
        let document = try BackupImporter.decode(try fixtureData())
        let preview = try BackupImporter(store: env.store).preview(document)

        #expect(preview.babyNames == ["Juniper", "Rowan"])
        #expect(preview.existingBabyNames.isEmpty)
        #expect(preview.sleeps == 14)
        #expect(preview.breastfeeds == 7)
        #expect(preview.bottles == 8)
        #expect(preview.diapers == 16)
        #expect(preview.vitaminD == 7)
        #expect(preview.weights == 3)
        #expect(preview.leapMarks == 2)
        #expect(preview.firstEvent == instant("2026-12-01T00:00:00Z"))
        #expect(preview.lastEvent == instant("2026-12-07T18:00:00Z"))
        #expect(preview.newRecords == 59)
        #expect(preview.existingRecords == 0)
        #expect(try env.store.household() == nil)
        #expect(try counts(env.store) == (0, 0, 0))
    }

    @Test func importIntoEmptyAppMatchesTheSourceData() throws {
        let env = try LocalTestEnv(now: { exportedNow })
        let document = try BackupImporter.decode(try fixtureData())
        try BackupImporter(store: env.store).importBackup(document)
        let store = env.store

        let household = try #require(try store.household())
        #expect(household.id == UUID(uuidString: "6f1d2c3b-0000-4000-8000-000000000001"))
        #expect(household.preferences?.vitaminDWarningHour == 15)
        #expect(household.babies.map(\.name) == ["Juniper", "Rowan"])
        let baby = try store.baby(id: juniper)
        #expect(baby.dueDate == "2026-10-01")
        #expect(try store.baby(id: rowan).dueDate == nil)

        // Today on the export day (Stockholm 2026-12-07).
        let today = try store.today(babyId: juniper, date: "2026-12-07")
        #expect(today.diaperCounts == DiaperCounts(total: 4, pee: 2, poop: 2, empty: 1))
        #expect(today.vitaminD?.at == instant("2026-12-07T08:00:00Z"))
        #expect(today.lastDiaper?.at == instant("2026-12-07T18:00:00Z"))
        #expect(today.lastSleep?.isActive == false)

        let rule = try store.babyDays(babyId: juniper, date: "2026-09-01", throughNow: true, now: exportedNow)
        let timeline = try store.events(babyId: juniper, day: try #require(rule.day("2026-12-07")))
        #expect(timeline.count == 9)
        let feed = try #require(timeline.first { $0.segments?.isEmpty == false })
        #expect(feed.segments?.map(\.side) == [.left, .right])
        #expect(feed.segments?.first?.endedAt == instant("2026-12-07T06:12:00Z"))
        #expect(feed.loggedByName == nil)
        #expect(timeline.contains { $0.notes == "Nap in the pram" && $0.loggedByName == "Parent A" })
        #expect(timeline.contains { $0.notes == "Before the size picker existed" && $0.loggedByName == nil })

        // 7 / 30 / 90-day charts: nights 22:00–06:30 Stockholm (the first from 01:00) plus a 75-minute nap.
        let sleep = try store.sleepHistory(babyId: juniper, endDate: "2026-12-07", days: .seven, rule: rule)
        #expect(sleep.map(\.date) == (1...7).map { String(format: "2026-12-%02d", $0) })
        #expect(sleep.map(\.totalMinutes) == [405, 585, 585, 585, 585, 585, 585])
        let feeds = try store.finishedBreastfeeds(babyId: juniper, since: "2026-09-01")
        let breast = BreastfeedingStats(feeds: feeds, rule: rule, days: 90).days
        #expect(breast.filter { $0.totalMinutes > 0 }.map(\.totalMinutes) == Array(repeating: 23, count: 7))
        let month = try store.sleepHistory(babyId: juniper, endDate: "2026-12-07", days: .thirty, rule: rule)
        #expect(month.reduce(0) { $0 + $1.totalMinutes } == sleep.reduce(0) { $0 + $1.totalMinutes })

        #expect(try store.weights(babyId: juniper).map(\.grams).sorted() == [4100, 4250, 4420])
        let marks = try store.leapMarks(babyId: juniper)
        #expect(marks.map(\.leapNumber) == [1, 2])
        #expect(marks.map(\.mark) == [.completed, .inProgress])
        #expect(marks.first?.markedByName == "Parent A")

        // Original UUIDs survive.
        let stored = try store.context.fetch(FetchDescriptor<StoredEvent>())
        #expect(Set(stored.map(\.id)) == Set(document.events.map(\.id)))
        #expect(try counts(store) == (2, 55, 2))
    }

    @Test func importAddsEverythingToTheSyncQueue() throws {
        let env = try LocalTestEnv(now: { exportedNow })
        var queued: [any PersistentModel] = []
        env.store.observeLocalChanges { queued += $0 }
        try BackupImporter(store: env.store).importBackup(try BackupImporter.decode(try fixtureData()))
        // 1 household + 2 babies + 55 events + 2 leap marks, in one save.
        #expect(queued.count == 60)
    }

    @Test func importIntoExistingHouseholdMergesAndAdoptsPreferences() throws {
        let env = try LocalTestEnv(now: { exportedNow })
        let own = try env.seedBaby(name: "Placeholder", birthDate: "2026-11-01")
        let householdId = try #require(try env.store.household()?.id)

        let importer = BackupImporter(store: env.store)
        let document = try BackupImporter.decode(try fixtureData())
        // A baby added before importing is named in the preview, though no UUID matches.
        #expect(try importer.preview(document).existingBabyNames == ["Placeholder"])
        try importer.importBackup(document)

        let household = try #require(try env.store.household())
        #expect(household.id == householdId)
        #expect(household.babies.map(\.name) == ["Juniper", "Rowan", "Placeholder"])
        #expect(household.babies.last?.id == own.id)
        #expect(household.preferences?.vitaminDWarningHour == 15)
        // The night before the 7th started on the 6th.
        #expect(try env.store.events(babyId: juniper, date: "2026-12-07").count == 8)
    }
}

/// AC3: idempotent re-import, and bad files change nothing.
@MainActor
struct BackupImportSafetyTests {
    @Test func reimportingTheSameFileAddsNothing() throws {
        let env = try LocalTestEnv(now: { exportedNow })
        let importer = BackupImporter(store: env.store)
        let document = try BackupImporter.decode(try fixtureData())
        try importer.importBackup(document)
        let todayBefore = try env.store.today(babyId: juniper, date: "2026-12-07")
        let rule = try env.store.babyDays(babyId: juniper, date: "2026-09-01", throughNow: true, now: exportedNow)
        let chartBefore = try env.store.sleepHistory(
            babyId: juniper, endDate: "2026-12-07", days: .ninety, rule: rule)

        let again = try importer.preview(document)
        #expect(again.existingBabyNames == ["Juniper", "Rowan"])
        #expect(again.newRecords == 0)
        #expect(again.existingRecords == 59)

        var queued = 0
        env.store.observeLocalChanges { queued += $0.count }
        try importer.importBackup(document)

        #expect(queued == 0)
        #expect(try counts(env.store) == (2, 55, 2))
        #expect(try env.store.context.fetch(FetchDescriptor<StoredHousehold>()).count == 1)
        #expect(try env.store.today(babyId: juniper, date: "2026-12-07") == todayBefore)
        #expect(
            try env.store.sleepHistory(babyId: juniper, endDate: "2026-12-07", days: .ninety, rule: rule) == chartBefore
        )
    }

    @Test func reimportAfterDeletingTheHouseholdRestoresEverything() throws {
        let env = try LocalTestEnv(now: { exportedNow })
        let importer = BackupImporter(store: env.store)
        let document = try BackupImporter.decode(try fixtureData())
        try importer.importBackup(document)
        try env.store.deleteHousehold()

        let preview = try importer.preview(document)
        #expect(preview.newRecords == 59)
        #expect(preview.existingBabyNames.isEmpty)
        try importer.importBackup(document)

        #expect(try env.store.household()?.babies.map(\.name) == ["Juniper", "Rowan"])
        #expect(try env.store.today(babyId: juniper, date: "2026-12-07").diaperCounts.total == 4)
        #expect(try env.store.leapMarks(babyId: juniper).count == 2)
        // The deleted household's tombstones are gone, so no UUID or record name has two rows.
        #expect(try counts(env.store) == (2, 55, 2))
    }

    @Test func anEventDeletedAfterImportStaysDeletedOnReimport() throws {
        let env = try LocalTestEnv(now: { exportedNow })
        let importer = BackupImporter(store: env.store)
        let document = try BackupImporter.decode(try fixtureData())
        try importer.importBackup(document)
        let nightSleep = UUID(uuidString: "6f1d2c3b-0000-4000-8000-000000000e01")!
        try env.store.deleteEvent(eventId: nightSleep)

        #expect(try importer.preview(document).newRecords == 0)
        try importer.importBackup(document)
        let rows = try env.store.context.fetch(FetchDescriptor<StoredEvent>()).filter { $0.id == nightSleep }
        #expect(rows.map { $0.deletedAt != nil } == [true])
    }

    @Test func vitaminDAndLeapMarksDeduplicateByMeaning() throws {
        let env = try LocalTestEnv(now: { exportedNow })
        let importer = BackupImporter(store: env.store)
        try importer.importBackup(try BackupImporter.decode(try fixtureData()))

        // The same dose and leap under new ids (e.g. logged on the phone before importing).
        var json = try #require(String(data: try fixtureData(), encoding: .utf8))
        for original in ["6f1d2c3b-0000-4000-8000-000000000e07", "6f1d2c3b-0000-4000-8000-0000000000c1"] {
            json = json.replacingOccurrences(of: original, with: UUID().uuidString.lowercased())
        }
        let renamed = try BackupImporter.decode(Data(json.utf8))
        #expect(try importer.preview(renamed).newRecords == 0)
        try importer.importBackup(renamed)
        #expect(try counts(env.store) == (2, 55, 2))
    }

    @Test func malformedJSONIsRejected() throws {
        #expect(throws: BackupImportError.unreadable) {
            try BackupImporter.decode(Data("not json".utf8))
        }
        #expect(throws: BackupImportError.unreadable) {
            try BackupImporter.decode(Data(#"{"hello": "world"}"#.utf8))
        }
    }

    @Test func unsupportedVersionIsRejected() throws {
        let json = try #require(String(data: try fixtureData(), encoding: .utf8))
            .replacingOccurrences(of: #""schemaVersion": 1"#, with: #""schemaVersion": 2"#)
        #expect(throws: BackupImportError.unsupportedVersion(2)) {
            try BackupImporter.decode(Data(json.utf8))
        }
    }

    @Test func invalidPayloadNamesTheField() throws {
        let json = try #require(String(data: try fixtureData(), encoding: .utf8))
            .replacingOccurrences(of: #""amountMl": 100"#, with: #""amountMl": "lots""#)
        #expect(throws: BackupImportError.invalid("events[6].data.amountMl")) {
            try BackupImporter.decode(Data(json.utf8))
        }
    }

    @Test func unknownBabyIsRejectedWithoutWriting() throws {
        let env = try LocalTestEnv(now: { exportedNow })
        let json = try #require(String(data: try fixtureData(), encoding: .utf8))
            .replacingOccurrences(
                of: #""id": "6f1d2c3b-0000-4000-8000-0000000000b2""#,
                with: #""id": "6f1d2c3b-0000-4000-8000-0000000000ff""#)
        let document = try BackupImporter.decode(Data(json.utf8))
        let importer = BackupImporter(store: env.store)

        #expect(throws: BackupImportError.invalid("events[50].babyId")) {
            try importer.preview(document)
        }
        #expect(throws: BackupImportError.invalid("events[50].babyId")) {
            try importer.importBackup(document)
        }
        #expect(try env.store.household() == nil)
        #expect(try counts(env.store) == (0, 0, 0))
    }

    @Test func invalidLeapNumberIsRejected() throws {
        let json = try #require(String(data: try fixtureData(), encoding: .utf8))
            .replacingOccurrences(of: #""leapNumber": 2"#, with: #""leapNumber": 11"#)
        #expect(throws: BackupImportError.invalid("leapMarks[1].leapNumber")) {
            try BackupImporter.decode(Data(json.utf8))
        }
    }
}

/// AC2/AC4: imported history uploads to iCloud and reaches the second caregiver.
@MainActor
struct BackupImportSyncTests {
    @Test func importedHistoryReachesTheSharedCaregiver() async throws {
        let cloud = InMemoryCloud()
        let owner = try await SyncPeer("Alex", cloud: cloud, now: exportedNow)
        try BackupImporter(store: owner.store).importBackup(try BackupImporter.decode(try fixtureData()))
        await owner.sync()
        let household = try owner.activeHousehold()
        #expect(cloud.recordCount(zone: household.zoneName) == 60)

        let caregiver = try await SyncPeer("Sam", cloud: cloud, now: exportedNow)
        cloud.share(zone: household.zoneName, with: "Sam")
        await caregiver.manager.handleAcceptedShare(zoneID: CloudRecordMapper.zoneID(for: household))

        #expect(
            try caregiver.store.today(babyId: juniper, date: "2026-12-07")
                == owner.store.today(babyId: juniper, date: "2026-12-07"))
        let rule = try caregiver.store.babyDays(
            babyId: juniper, date: "2026-11-30", throughNow: true, now: exportedNow)
        #expect(
            try caregiver.store.sleepHistory(babyId: juniper, endDate: "2026-12-07", days: .seven, rule: rule)
                .map(\.totalMinutes)
                == [405, 585, 585, 585, 585, 585, 585])
        #expect(try caregiver.store.leapMarks(babyId: juniper).count == 2)
    }

    @Test func reimportAfterDeletingTheHouseholdUploadsAgain() async throws {
        let cloud = InMemoryCloud()
        let owner = try await SyncPeer("Alex", cloud: cloud, now: exportedNow)
        let importer = BackupImporter(store: owner.store)
        let document = try BackupImporter.decode(try fixtureData())
        try importer.importBackup(document)
        await owner.sync()
        try owner.store.deleteHousehold()
        await owner.sync()

        try importer.importBackup(document)
        await owner.sync()
        let household = try owner.activeHousehold()
        #expect(cloud.recordCount(zone: household.zoneName) == 60)
    }
}
