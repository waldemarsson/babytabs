import CloudKit
import Foundation
import SwiftData

/// Which CloudKit database a household's zone lives in: `private` for households this user owns,
/// `shared` for one another caregiver shared. Matches `StoredHousehold.zoneScope`.
nonisolated enum CloudScope: String, Sendable, CaseIterable {
    case `private`, shared
}

/// CloudKit record types and field names. The Production schema is append-only: never rename these,
/// only add (see `docs/cloudkit-setup.md`).
nonisolated enum CloudSchema {
    enum RecordType {
        static let household = "Household"
        static let baby = "Baby"
        static let event = "BabyEvent"
        static let leapMark = "BabyLeapMark"
    }

    enum Field {
        static let createdAt = "createdAt"
        static let updatedAt = "updatedAt"
        static let deletedAt = "deletedAt"
        static let trackSleep = "trackSleep"
        static let trackFeed = "trackFeed"
        static let trackDiaper = "trackDiaper"
        static let trackVitaminD = "trackVitaminD"
        static let trackDevelopment = "trackDevelopment"
        static let vitaminDWarningEnabled = "vitaminDWarningEnabled"
        static let vitaminDWarningHour = "vitaminDWarningHour"
        static let householdId = "householdId"
        static let name = "name"
        static let birthDate = "birthDate"
        static let dueDate = "dueDate"
        static let avatarColor = "avatarColor"
        static let eventId = "eventId"
        static let babyId = "babyId"
        static let type = "type"
        static let startTime = "startTime"
        static let endTime = "endTime"
        static let notes = "notes"
        static let loggedByName = "loggedByName"
        static let eventDate = "eventDate"
        static let data = "data"
        static let leapNumber = "leapNumber"
        static let mark = "mark"
        static let markedAt = "markedAt"
        static let markedByName = "markedByName"
    }
}

/// Maps the SwiftData models to and from `CKRecord`s. Record names are deterministic so the same
/// entity gets the same `CKRecord.ID` on every device; Vitamin D (one per baby per Stockholm day) and
/// leap marks (one per baby per leap) are keyed by meaning, not by local UUID, so offline duplicates
/// collide on the server and go through conflict resolution instead of both surviving.
enum CloudRecordMapper {
    private typealias F = CloudSchema.Field

    // MARK: Record names

    static func recordName(household id: UUID) -> String { "household-\(id.uuidString.lowercased())" }
    static func recordName(baby id: UUID) -> String { "baby-\(id.uuidString.lowercased())" }

    static func recordName(for event: StoredEvent) -> String {
        if event.type == LocalEventType.vitamind.rawValue {
            let day = event.eventDate ?? AppTimeZone.appDateString(at: event.startTime)
            return "vitamind-\(event.babyId.uuidString.lowercased())-\(day)"
        }
        return "event-\(event.id.uuidString.lowercased())"
    }

    static func recordName(leapMarkBaby babyId: UUID, leapNumber: Int) -> String {
        "leap-\(babyId.uuidString.lowercased())-\(leapNumber)"
    }

    static func zoneID(for household: StoredHousehold) -> CKRecordZone.ID {
        CKRecordZone.ID(zoneName: household.zoneName, ownerName: household.zoneOwnerName ?? CKCurrentUserDefaultName)
    }

    // MARK: Local → CKRecord

    static func record(for household: StoredHousehold) -> CKRecord {
        let record = baseRecord(CloudSchema.RecordType.household, name: recordName(household: household.id), zoneID: zoneID(for: household), systemFields: household.ckSystemFields)
        record[F.createdAt] = household.createdAt
        record[F.updatedAt] = household.updatedAt
        record[F.deletedAt] = household.deletedAt
        record[F.trackSleep] = household.trackSleep
        record[F.trackFeed] = household.trackFeed
        record[F.trackDiaper] = household.trackDiaper
        record[F.trackVitaminD] = household.trackVitaminD
        record[F.trackDevelopment] = household.trackDevelopment
        record[F.vitaminDWarningEnabled] = household.vitaminDWarningEnabled
        record[F.vitaminDWarningHour] = household.vitaminDWarningHour
        return record
    }

    static func record(for baby: StoredBaby, zoneID: CKRecordZone.ID) -> CKRecord {
        let record = baseRecord(CloudSchema.RecordType.baby, name: recordName(baby: baby.id), zoneID: zoneID, systemFields: baby.ckSystemFields)
        record[F.householdId] = baby.householdId.uuidString.lowercased()
        record[F.name] = baby.name
        record[F.birthDate] = baby.birthDate
        record[F.dueDate] = baby.dueDate
        record[F.avatarColor] = baby.avatarColor
        record[F.createdAt] = baby.createdAt
        record[F.updatedAt] = baby.updatedAt
        record[F.deletedAt] = baby.deletedAt
        return record
    }

    static func record(for event: StoredEvent, zoneID: CKRecordZone.ID) -> CKRecord {
        let record = baseRecord(CloudSchema.RecordType.event, name: recordName(for: event), zoneID: zoneID, systemFields: event.ckSystemFields)
        record[F.eventId] = event.id.uuidString.lowercased()
        record[F.babyId] = event.babyId.uuidString.lowercased()
        record[F.type] = event.type
        record[F.startTime] = event.startTime
        record[F.endTime] = event.endTime
        record[F.createdAt] = event.createdAt
        record[F.updatedAt] = event.updatedAt
        record[F.deletedAt] = event.deletedAt
        record[F.notes] = event.notes
        record[F.loggedByName] = event.loggedByName
        record[F.eventDate] = event.eventDate
        record[F.data] = event.dataJSON
        return record
    }

    static func record(for mark: StoredLeapMark, zoneID: CKRecordZone.ID) -> CKRecord {
        let record = baseRecord(CloudSchema.RecordType.leapMark, name: recordName(leapMarkBaby: mark.babyId, leapNumber: mark.leapNumber), zoneID: zoneID, systemFields: mark.ckSystemFields)
        record[F.babyId] = mark.babyId.uuidString.lowercased()
        record[F.leapNumber] = mark.leapNumber
        record[F.mark] = mark.mark
        record[F.markedAt] = mark.markedAt
        record[F.markedByName] = mark.markedByName
        record[F.updatedAt] = mark.updatedAt
        record[F.deletedAt] = mark.deletedAt
        return record
    }

    // MARK: System fields

    static func systemFields(of record: CKRecord) -> Data {
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: coder)
        coder.finishEncoding()
        return coder.encodedData
    }

    /// The record restored from its archived system fields (so the server sees the last change tag
    /// this device knew), or a fresh one when there are none or they don't decode.
    private static func baseRecord(_ type: String, name: String, zoneID: CKRecordZone.ID, systemFields: Data?) -> CKRecord {
        let id = CKRecord.ID(recordName: name, zoneID: zoneID)
        if let systemFields, let coder = try? NSKeyedUnarchiver(forReadingFrom: systemFields) {
            coder.requiresSecureCoding = true
            defer { coder.finishDecoding() }
            if let restored = CKRecord(coder: coder), restored.recordID == id {
                return restored
            }
        }
        return CKRecord(recordType: type, recordID: id)
    }

    // MARK: CKRecord → Local

    /// Upserts the record into `context` (without saving) and archives its system fields.
    /// Records that are malformed are skipped rather than failing the whole batch.
    static func apply(_ record: CKRecord, scope: CloudScope, to context: ModelContext) throws {
        switch record.recordType {
        case CloudSchema.RecordType.household: try applyHousehold(record, scope: scope, context: context)
        case CloudSchema.RecordType.baby: try applyBaby(record, context: context)
        case CloudSchema.RecordType.event: try applyEvent(record, context: context)
        case CloudSchema.RecordType.leapMark: try applyLeapMark(record, context: context)
        default: break
        }
    }

    private static func applyHousehold(_ record: CKRecord, scope: CloudScope, context: ModelContext) throws {
        guard let id = uuid(fromRecordName: record.recordID.recordName, prefix: "household-") else { return }
        let stored = try context.fetch(FetchDescriptor<StoredHousehold>()).first { $0.id == id }
            ?? insert(StoredHousehold(id: id), into: context)
        let zone = record.recordID.zoneID
        stored.zoneScope = scope.rawValue
        stored.zoneName = zone.zoneName
        stored.zoneOwnerName = zone.ownerName == CKCurrentUserDefaultName ? nil : zone.ownerName
        stored.createdAt = record[F.createdAt] as? Date ?? stored.createdAt
        stored.updatedAt = record[F.updatedAt] as? Date ?? stored.updatedAt
        stored.deletedAt = record[F.deletedAt] as? Date
        stored.trackSleep = record[F.trackSleep] as? Bool ?? stored.trackSleep
        stored.trackFeed = record[F.trackFeed] as? Bool ?? stored.trackFeed
        stored.trackDiaper = record[F.trackDiaper] as? Bool ?? stored.trackDiaper
        stored.trackVitaminD = record[F.trackVitaminD] as? Bool ?? stored.trackVitaminD
        stored.trackDevelopment = record[F.trackDevelopment] as? Bool ?? stored.trackDevelopment
        stored.vitaminDWarningEnabled = record[F.vitaminDWarningEnabled] as? Bool ?? stored.vitaminDWarningEnabled
        stored.vitaminDWarningHour = record[F.vitaminDWarningHour] as? Int ?? stored.vitaminDWarningHour
        stored.ckSystemFields = systemFields(of: record)
    }

    private static func applyBaby(_ record: CKRecord, context: ModelContext) throws {
        guard let id = uuid(fromRecordName: record.recordID.recordName, prefix: "baby-"),
              let householdId = uuid(record[F.householdId]),
              let name = record[F.name] as? String,
              let birthDate = record[F.birthDate] as? String
        else { return }
        let stored = try context.fetch(FetchDescriptor<StoredBaby>()).first { $0.id == id }
            ?? insert(StoredBaby(id: id, householdId: householdId, name: name, birthDate: birthDate, avatarColor: AvatarColor.sage.rawValue), into: context)
        stored.householdId = householdId
        stored.name = name
        stored.birthDate = birthDate
        stored.dueDate = record[F.dueDate] as? String
        stored.avatarColor = record[F.avatarColor] as? String ?? stored.avatarColor
        stored.createdAt = record[F.createdAt] as? Date ?? stored.createdAt
        stored.updatedAt = record[F.updatedAt] as? Date ?? stored.updatedAt
        stored.deletedAt = record[F.deletedAt] as? Date
        stored.ckSystemFields = systemFields(of: record)
    }

    private static func applyEvent(_ record: CKRecord, context: ModelContext) throws {
        guard let eventId = uuid(record[F.eventId]),
              let babyId = uuid(record[F.babyId]),
              let type = record[F.type] as? String,
              let startTime = record[F.startTime] as? Date
        else { return }
        let stored = try existingEvent(recordName: record.recordID.recordName, eventId: eventId, context: context)
            ?? insert(StoredEvent(id: eventId, babyId: babyId, type: type, startTime: startTime), into: context)
        // Vitamin D rows converge on the winning dose's id, so every device shows the same event.
        stored.id = eventId
        stored.babyId = babyId
        stored.type = type
        stored.startTime = startTime
        stored.endTime = record[F.endTime] as? Date
        stored.createdAt = record[F.createdAt] as? Date ?? stored.createdAt
        stored.updatedAt = record[F.updatedAt] as? Date ?? stored.updatedAt
        stored.deletedAt = record[F.deletedAt] as? Date
        stored.notes = record[F.notes] as? String
        stored.loggedByName = record[F.loggedByName] as? String
        stored.eventDate = record[F.eventDate] as? String
        stored.dataJSON = record[F.data] as? String ?? "{}"
        stored.ckSystemFields = systemFields(of: record)
    }

    private static func applyLeapMark(_ record: CKRecord, context: ModelContext) throws {
        guard let babyId = uuid(record[F.babyId]),
              let leapNumber = record[F.leapNumber] as? Int,
              let mark = record[F.mark] as? String
        else { return }
        let stored = try context.fetch(FetchDescriptor<StoredLeapMark>()).first { $0.babyId == babyId && $0.leapNumber == leapNumber }
            ?? insert(StoredLeapMark(babyId: babyId, leapNumber: leapNumber, mark: mark), into: context)
        stored.mark = mark
        stored.markedAt = record[F.markedAt] as? Date ?? stored.markedAt
        stored.markedByName = record[F.markedByName] as? String
        stored.updatedAt = record[F.updatedAt] as? Date ?? stored.updatedAt
        stored.deletedAt = record[F.deletedAt] as? Date
        stored.ckSystemFields = systemFields(of: record)
    }

    // MARK: Lookup

    /// The local event a record name refers to. A Vitamin D name can match several local rows (a
    /// deleted dose and a re-logged one); the live one wins.
    static func existingEvent(recordName: String, eventId: UUID? = nil, context: ModelContext) throws -> StoredEvent? {
        if recordName.hasPrefix("vitamind-") {
            // "vitamind-<baby uuid>-<day>": the day may come from `startTime` in Stockholm time,
            // which a predicate can't compute, so narrow to the baby's doses and match in Swift.
            let vitamind = LocalEventType.vitamind.rawValue
            guard let babyId = UUID(uuidString: String(recordName.dropFirst("vitamind-".count).prefix(36))) else { return nil }
            return try context.fetch(FetchDescriptor<StoredEvent>(predicate: #Predicate { $0.babyId == babyId && $0.type == vitamind }))
                .filter { Self.recordName(for: $0) == recordName }
                .max { lhs, rhs in
                    if (lhs.deletedAt == nil) != (rhs.deletedAt == nil) { return lhs.deletedAt != nil }
                    return lhs.updatedAt < rhs.updatedAt
                }
        }
        guard let id = eventId ?? uuid(fromRecordName: recordName, prefix: "event-") else { return nil }
        var descriptor = FetchDescriptor<StoredEvent>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        // Matching unsaved changes costs O(changed rows) per fetch, which is quadratic over a sync
        // batch that touches every row, so look in the saved store only. Nothing needs an unsaved
        // insert: local writes save at once, and a sync batch names each record once and saves
        // when it ends. A delete made earlier in the batch still hides the row.
        descriptor.includePendingChanges = false
        return try context.fetch(descriptor).first.flatMap { $0.isDeleted ? nil : $0 }
    }

    static func uuid(fromRecordName name: String, prefix: String) -> UUID? {
        guard name.hasPrefix(prefix) else { return nil }
        return UUID(uuidString: String(name.dropFirst(prefix.count)))
    }

    private static func uuid(_ value: Any?) -> UUID? {
        (value as? String).flatMap(UUID.init(uuidString:))
    }

    private static func insert<T: PersistentModel>(_ model: T, into context: ModelContext) -> T {
        context.insert(model)
        return model
    }
}
