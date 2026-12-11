import Foundation

/// The backup JSON `scripts/export-nas-sqlite.py` writes from the NAS database (`schemaVersion` 1).
public struct BackupDocument: Decodable, Sendable {
    public static let supportedVersion = 1

    public struct HouseholdRecord: Decodable, Sendable {
        public let id: UUID
        public let createdAt: Date
        public let preferences: HouseholdPreferences

        public init(id: UUID, createdAt: Date, preferences: HouseholdPreferences) {
            self.id = id
            self.createdAt = createdAt
            self.preferences = preferences
        }
    }

    public struct BabyRecord: Decodable, Sendable {
        public let id: UUID
        public let name: String
        public let birthDate: String
        public let dueDate: String?
        public let avatarColor: AvatarColor
        public let createdAt: Date

        public init(
            id: UUID, name: String, birthDate: String, dueDate: String?, avatarColor: AvatarColor, createdAt: Date
        ) {
            self.id = id
            self.name = name
            self.birthDate = birthDate
            self.dueDate = dueDate
            self.avatarColor = avatarColor
            self.createdAt = createdAt
        }
    }

    public struct EventRecord: Decodable, Sendable {
        public let id: UUID
        public let babyId: UUID
        public let type: LocalEventType
        public let startTime: Date
        public let endTime: Date?
        public let createdAt: Date
        public let updatedAt: Date
        public let notes: String?
        public let loggedByName: String?
        public let eventDate: String?
        /// `data` decoded as the type's payload (which validates it), re-encoded the way the app stores it.
        public let dataJSON: String

        private enum CodingKeys: String, CodingKey {
            case id, babyId, type, startTime, endTime, createdAt, updatedAt, notes, loggedByName, eventDate, data
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try container.decode(UUID.self, forKey: .id)
            babyId = try container.decode(UUID.self, forKey: .babyId)
            type = try container.decode(LocalEventType.self, forKey: .type)
            startTime = try container.decode(Date.self, forKey: .startTime)
            endTime = try container.decodeIfPresent(Date.self, forKey: .endTime)
            createdAt = try container.decode(Date.self, forKey: .createdAt)
            updatedAt = try container.decode(Date.self, forKey: .updatedAt)
            notes = try container.decodeIfPresent(String.self, forKey: .notes)
            loggedByName = try container.decodeIfPresent(String.self, forKey: .loggedByName)
            eventDate = try container.decodeIfPresent(String.self, forKey: .eventDate)
            dataJSON =
                switch type {
                case .sleep: "{}"
                case .bottle: LocalEventJSON.encode(try container.decode(BottleFeedPayload.self, forKey: .data))
                case .breast: LocalEventJSON.encode(try container.decode(BreastFeedPayload.self, forKey: .data))
                case .diaper: LocalEventJSON.encode(try container.decode(DiaperPayload.self, forKey: .data))
                case .weight: LocalEventJSON.encode(try container.decode(WeightPayload.self, forKey: .data))
                case .vitamind: LocalEventJSON.encode(try container.decode(VitaminDPayload.self, forKey: .data))
                }
        }
    }

    public struct LeapMarkRecord: Decodable, Sendable {
        public let id: UUID
        public let babyId: UUID
        public let leapNumber: Int
        public let mark: LeapMark
        public let markedAt: Date
        public let markedByName: String?

        public init(id: UUID, babyId: UUID, leapNumber: Int, mark: LeapMark, markedAt: Date, markedByName: String?) {
            self.id = id
            self.babyId = babyId
            self.leapNumber = leapNumber
            self.mark = mark
            self.markedAt = markedAt
            self.markedByName = markedByName
        }
    }

    public let schemaVersion: Int
    public let household: HouseholdRecord
    public let babies: [BabyRecord]
    public let events: [EventRecord]
    public let leapMarks: [LeapMarkRecord]

    public init(
        schemaVersion: Int, household: HouseholdRecord, babies: [BabyRecord], events: [EventRecord],
        leapMarks: [LeapMarkRecord]
    ) {
        self.schemaVersion = schemaVersion
        self.household = household
        self.babies = babies
        self.events = events
        self.leapMarks = leapMarks
    }
}

extension LocalEventType: Decodable {}

public enum BackupImportError: Error, Equatable, Sendable {
    /// Not JSON, or JSON that isn't a BabyTabs backup.
    case unreadable
    case unsupportedVersion(Int)
    /// A backup with a bad value; the associated value is its path, e.g. `events[6].data.amountMl`.
    case invalid(String)
}

/// What an import would add, shown before anything is written.
public struct BackupPreview: Equatable, Sendable {
    public var babyNames: [String] = []
    /// Live babies already in the household: a re-import, or a baby added before importing.
    public var existingBabyNames: [String] = []
    public var sleeps = 0
    public var breastfeeds = 0
    public var bottles = 0
    public var diapers = 0
    public var vitaminD = 0
    public var weights = 0
    public var leapMarks = 0
    public var firstEvent: Date?
    public var lastEvent: Date?
    /// Babies, events and leap marks the import adds, and those it skips because they're already here.
    public var newRecords = 0
    public var existingRecords = 0

    public init() {}
}

extension BackupDocument {
    /// Parses and validates a backup file. Off the main actor: a year of history is a few MB.
    public static func decode(_ data: Data) throws -> BackupDocument {
        struct VersionProbe: Decodable { let schemaVersion: Int }
        let decoder = LocalEventJSON.makeDecoder()
        guard let probe = try? decoder.decode(VersionProbe.self, from: data) else {
            throw BackupImportError.unreadable
        }
        guard probe.schemaVersion == BackupDocument.supportedVersion else {
            throw BackupImportError.unsupportedVersion(probe.schemaVersion)
        }
        let document: BackupDocument
        do {
            document = try decoder.decode(BackupDocument.self, from: data)
        } catch let error as DecodingError {
            throw BackupImportError.invalid(path(of: error))
        }
        try validate(document)
        return document
    }

    /// The checks a backup must pass that its JSON types can't express.
    private static func validate(_ document: BackupDocument) throws {
        guard (0...23).contains(document.household.preferences.vitaminDWarningHour) else {
            throw BackupImportError.invalid("household.preferences.vitaminDWarningHour")
        }
        for (index, baby) in document.babies.enumerated() {
            if baby.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                throw BackupImportError.invalid("babies[\(index)].name")
            }
            if (try? AppTimeZone.dayRange(baby.birthDate)) == nil {
                throw BackupImportError.invalid("babies[\(index)].birthDate")
            }
            if let dueDate = baby.dueDate, (try? AppTimeZone.dayRange(dueDate)) == nil {
                throw BackupImportError.invalid("babies[\(index)].dueDate")
            }
        }
        for (index, event) in document.events.enumerated() {
            if let endTime = event.endTime, endTime < event.startTime {
                throw BackupImportError.invalid("events[\(index)].endTime")
            }
            if let eventDate = event.eventDate, (try? AppTimeZone.dayRange(eventDate)) == nil {
                throw BackupImportError.invalid("events[\(index)].eventDate")
            }
        }
        for (index, mark) in document.leapMarks.enumerated()
        where !(LeapSchedule.minLeapNumber...LeapSchedule.maxLeapNumber).contains(mark.leapNumber) {
            throw BackupImportError.invalid("leapMarks[\(index)].leapNumber")
        }
    }

    /// `events[6].data.amountMl` for the value that failed to decode.
    private static func path(of error: DecodingError) -> String {
        let codingPath: [any CodingKey] =
            switch error {
            case .typeMismatch(_, let context), .valueNotFound(_, let context), .dataCorrupted(let context):
                context.codingPath
            case .keyNotFound(let key, let context): context.codingPath + [key]
            @unknown default: []
            }
        return codingPath.reduce("") { path, key in
            if let index = key.intValue { return path + "[\(index)]" }
            return path.isEmpty ? key.stringValue : path + "." + key.stringValue
        }
    }
}
