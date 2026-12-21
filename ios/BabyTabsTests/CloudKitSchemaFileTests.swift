import BabyTabsCore
import CloudKit
import Foundation
import Testing

@testable import BabyTabs

/// `ios/cloudkit-schema.ckdb` is what gets imported and deployed to Production; a field the mapper
/// writes but the file lacks fails every TestFlight save. Every optional field is set here so nil
/// fields (which CloudKit drops) are covered too.
struct CloudKitSchemaFileTests {
    private static let schemaURL = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "cloudkit-schema.ckdb")

    /// Record type → field → ckdb type, parsed from the schema file (empty when the file is missing).
    private static func declaredSchema() -> [String: [String: String]] {
        let text = (try? String(contentsOf: schemaURL, encoding: .utf8)) ?? ""
        var schema: [String: [String: String]] = [:]
        for match in text.matches(of: /RECORD TYPE "?([\w.]+)"? \(([^;]*)\);/) {
            var fields: [String: String] = [:]
            for field in match.output.2.matches(of: /"?([\w.]+)"?\s+([A-Z0-9<>]+)/) {
                fields[String(field.output.1)] = String(field.output.2)
            }
            schema[String(match.output.1)] = fields
        }
        return schema
    }

    private static func ckdbType(of value: __CKRecordObjCValue) -> String {
        switch value {
        case is Date: "TIMESTAMP"
        case is String: "STRING"
        case is NSNumber: "INT64"
        default: "unsupported \(type(of: value))"
        }
    }

    @MainActor
    private static func fullRecords() -> [CKRecord] {
        let zoneID = CKRecordZone.ID(zoneName: "household-test", ownerName: CKCurrentUserDefaultName)
        let now = Date(timeIntervalSince1970: 1_780_000_000)
        let householdId = UUID()
        let household = StoredHousehold(
            id: householdId, createdAt: now, updatedAt: now, deletedAt: now,
            preferences: HouseholdPreferences(
                trackSleep: true, trackFeed: true, trackDiaper: true, trackVitaminD: true, trackDevelopment: true,
                vitaminDWarningEnabled: true, vitaminDWarningHour: 18),
            zoneScope: "private", zoneName: "household-test"
        )
        let baby = StoredBaby(
            householdId: householdId, name: "Test Baby", birthDate: "2026-06-01", dueDate: "2026-06-10",
            avatarColor: "sage", createdAt: now, updatedAt: now)
        baby.deletedAt = now
        baby.nightWindow = NightWindow(startMinute: 19 * 60, endMinute: 8 * 60)!
        let event = StoredEvent(
            babyId: baby.id, type: "sleep", startTime: now, endTime: now, createdAt: now, updatedAt: now,
            deletedAt: now, notes: "note", loggedByName: "Alex", eventDate: "2026-07-01", dataJSON: "{}")
        let mark = StoredLeapMark(
            babyId: baby.id, leapNumber: 1, mark: "completed", markedAt: now, markedByName: "Sam", updatedAt: now)
        mark.deletedAt = now
        return [
            CloudRecordMapper.record(for: household),
            CloudRecordMapper.record(for: baby, zoneID: zoneID),
            CloudRecordMapper.record(for: event, zoneID: zoneID),
            CloudRecordMapper.record(for: mark, zoneID: zoneID),
        ]
    }

    @MainActor
    @Test func schemaFileDeclaresEveryFieldTheMapperWrites() {
        let schema = Self.declaredSchema()
        for record in Self.fullRecords() {
            let declared = schema[record.recordType] ?? [:]
            #expect(!declared.isEmpty, "\(record.recordType) missing from cloudkit-schema.ckdb")
            for key in record.allKeys() {
                let expected = Self.ckdbType(of: record[key]!)
                #expect(declared[key] == expected, "\(record.recordType).\(key) should be \(expected)")
            }
        }
    }

    /// CloudKit manages `cloudkit.share`, but `import-schema` replaces the whole Development schema:
    /// a file without it is a delete CloudKit rejects, failing every import.
    @Test func schemaFileDeclaresTheShareType() {
        let share = Self.declaredSchema()["cloudkit.share"] ?? [:]
        #expect(
            share["cloudkit.title"] == "STRING",
            "cloudkit.share with cloudkit.title STRING missing from cloudkit-schema.ckdb")
    }
}
