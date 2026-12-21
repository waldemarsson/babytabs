import BabyTabsCore
import Foundation
import SwiftData

@Model
final class StoredHousehold {
    var id: UUID
    var createdAt: Date
    var updatedAt: Date
    var deletedAt: Date?

    var trackSleep: Bool
    var trackFeed: Bool
    var trackDiaper: Bool
    var trackVitaminD: Bool
    var trackDevelopment: Bool
    var vitaminDWarningEnabled: Bool
    var vitaminDWarningHour: Int

    var zoneScope: String
    var zoneName: String
    var zoneOwnerName: String?
    var ckSystemFields: Data?

    init(
        id: UUID = UUID(),
        createdAt: Date = .now,
        updatedAt: Date = .now,
        deletedAt: Date? = nil,
        preferences: HouseholdPreferences = .default,
        zoneScope: String = "private",
        zoneName: String = "",
        zoneOwnerName: String? = nil,
        ckSystemFields: Data? = nil
    ) {
        self.id = id
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.trackSleep = preferences.trackSleep
        self.trackFeed = preferences.trackFeed
        self.trackDiaper = preferences.trackDiaper
        self.trackVitaminD = preferences.trackVitaminD
        self.trackDevelopment = preferences.trackDevelopment
        self.vitaminDWarningEnabled = preferences.vitaminDWarningEnabled
        self.vitaminDWarningHour = preferences.vitaminDWarningHour
        self.zoneScope = zoneScope
        self.zoneName = zoneName
        self.zoneOwnerName = zoneOwnerName
        self.ckSystemFields = ckSystemFields
    }

    var preferences: HouseholdPreferences {
        get {
            HouseholdPreferences(
                trackSleep: trackSleep,
                trackFeed: trackFeed,
                trackDiaper: trackDiaper,
                trackVitaminD: trackVitaminD,
                trackDevelopment: trackDevelopment,
                vitaminDWarningEnabled: vitaminDWarningEnabled,
                vitaminDWarningHour: vitaminDWarningHour
            )
        }
        set {
            trackSleep = newValue.trackSleep
            trackFeed = newValue.trackFeed
            trackDiaper = newValue.trackDiaper
            trackVitaminD = newValue.trackVitaminD
            trackDevelopment = newValue.trackDevelopment
            vitaminDWarningEnabled = newValue.vitaminDWarningEnabled
            vitaminDWarningHour = newValue.vitaminDWarningHour
        }
    }
}

@Model
final class StoredBaby {
    var id: UUID
    var householdId: UUID
    var name: String
    var birthDate: String
    var dueDate: String?
    var avatarColor: String
    var createdAt: Date
    var updatedAt: Date
    var deletedAt: Date?
    var ckSystemFields: Data?
    /// The baby's night window (SWF-114); both `nil` = `NightWindow.default`.
    var nightWindowStartMinute: Int? = nil
    var nightWindowEndMinute: Int? = nil

    /// A missing, partial or out-of-range pair reads as the default; the default is stored as `nil`.
    var nightWindow: NightWindow {
        get { NightWindow.resolve(startMinute: nightWindowStartMinute, endMinute: nightWindowEndMinute) }
        set {
            let custom = newValue != .default
            nightWindowStartMinute = custom ? newValue.startMinute : nil
            nightWindowEndMinute = custom ? newValue.endMinute : nil
        }
    }

    init(
        id: UUID = UUID(),
        householdId: UUID,
        name: String,
        birthDate: String,
        dueDate: String? = nil,
        avatarColor: String,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        deletedAt: Date? = nil,
        ckSystemFields: Data? = nil
    ) {
        self.id = id
        self.householdId = householdId
        self.name = name
        self.birthDate = birthDate
        self.dueDate = dueDate
        self.avatarColor = avatarColor
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.ckSystemFields = ckSystemFields
    }
}

@Model
final class StoredEvent {
    var id: UUID
    var babyId: UUID
    var type: String
    var startTime: Date
    var endTime: Date?
    var createdAt: Date
    var updatedAt: Date
    var deletedAt: Date?
    var notes: String?
    var loggedByName: String?
    var eventDate: String?
    var dataJSON: String
    var ckSystemFields: Data?

    init(
        id: UUID = UUID(),
        babyId: UUID,
        type: String,
        startTime: Date,
        endTime: Date? = nil,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        deletedAt: Date? = nil,
        notes: String? = nil,
        loggedByName: String? = nil,
        eventDate: String? = nil,
        dataJSON: String = "{}",
        ckSystemFields: Data? = nil
    ) {
        self.id = id
        self.babyId = babyId
        self.type = type
        self.startTime = startTime
        self.endTime = endTime
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.notes = notes
        self.loggedByName = loggedByName
        self.eventDate = eventDate
        self.dataJSON = dataJSON
        self.ckSystemFields = ckSystemFields
    }
}

@Model
final class StoredLeapMark {
    var id: UUID
    var babyId: UUID
    var leapNumber: Int
    var mark: String
    var markedAt: Date
    var markedByName: String?
    var updatedAt: Date
    var deletedAt: Date?
    var ckSystemFields: Data?

    init(
        id: UUID = UUID(),
        babyId: UUID,
        leapNumber: Int,
        mark: String,
        markedAt: Date = .now,
        markedByName: String? = nil,
        updatedAt: Date = .now,
        deletedAt: Date? = nil,
        ckSystemFields: Data? = nil
    ) {
        self.id = id
        self.babyId = babyId
        self.leapNumber = leapNumber
        self.mark = mark
        self.markedAt = markedAt
        self.markedByName = markedByName
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.ckSystemFields = ckSystemFields
    }
}

nonisolated enum LocalModelContainer {
    static let schema = Schema([
        StoredHousehold.self,
        StoredBaby.self,
        StoredEvent.self,
        StoredLeapMark.self,
    ])

    static func make(inMemory: Bool = false, url: URL? = nil) throws -> ModelContainer {
        let config: ModelConfiguration =
            if let url {
                ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
            } else {
                ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory, cloudKitDatabase: .none)
            }
        return try ModelContainer(for: schema, configurations: [config])
    }
}
