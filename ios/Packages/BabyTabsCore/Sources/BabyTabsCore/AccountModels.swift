import Foundation

/// The parts of `HouseholdResponse` the app reads so far; unknown fields are ignored.
public struct Household: Decodable, Sendable, Equatable {
    public let id: UUID
    public var inviteCode: String
    /// Oldest first, so the newest baby is the last.
    public let babies: [Baby]
    /// Oldest first; the Settings household screen's list.
    public var members: [HouseholdMember] = []
    /// `nil` when missing or undecodable: "not yet known", which never hides a tile or warns.
    public var preferences: HouseholdPreferences? = nil

    public init(
        id: UUID, inviteCode: String, babies: [Baby], members: [HouseholdMember] = [],
        preferences: HouseholdPreferences? = nil
    ) {
        self.id = id
        self.inviteCode = inviteCode
        self.babies = babies
        self.members = members
        self.preferences = preferences
    }
}

extension Household {
    private enum CodingKeys: String, CodingKey { case id, inviteCode, babies, members, preferences }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try c.decode(UUID.self, forKey: .id),
            inviteCode: try c.decode(String.self, forKey: .inviteCode),
            babies: try c.decode([Baby].self, forKey: .babies),
            members: try c.decodeIfPresent([HouseholdMember].self, forKey: .members) ?? [],
            preferences: try? c.decodeIfPresent(HouseholdPreferences.self, forKey: .preferences)
        )
    }
}

public struct Baby: Decodable, Sendable, Equatable {
    public let id: UUID
    public let name: String
    /// `yyyy-MM-dd`.
    public let birthDate: String
    public let avatarColor: AvatarColor
    /// `yyyy-MM-dd`. Only `GET/PATCH /babies/{id}` carry it; the household's baby list leaves it out.
    public var dueDate: String? = nil
    /// The baby's night, shared across caregivers (SWF-114).
    public var nightWindow: NightWindow = .default

    private enum CodingKeys: String, CodingKey { case id, name, birthDate, avatarColor, dueDate }

    public init(
        id: UUID, name: String, birthDate: String, avatarColor: AvatarColor, dueDate: String? = nil,
        nightWindow: NightWindow = .default
    ) {
        self.id = id
        self.name = name
        self.birthDate = birthDate
        self.avatarColor = avatarColor
        self.dueDate = dueDate
        self.nightWindow = nightWindow
    }
}

public struct HouseholdMember: Decodable, Sendable, Equatable {
    public let userId: UUID
    /// `nil` until the member finishes the name step.
    public let name: String?
    public let isAdmin: Bool
    public let joinedAt: Date

    public init(userId: UUID, name: String?, isAdmin: Bool, joinedAt: Date) {
        self.userId = userId
        self.name = name
        self.isAdmin = isAdmin
        self.joinedAt = joinedAt
    }
}

public enum AvatarColor: String, Codable, Sendable, CaseIterable {
    case sage, peach, blue, lavender
}

/// `POST /babies`. `dueDate` is encoded even when `nil`: the backend reads a missing and a null
/// due date the same, and an explicit null says "none" on purpose.
public struct NewBaby: Encodable, Sendable, Equatable {
    public let name: String
    public let birthDate: String
    public let dueDate: String?
    public let avatarColor: AvatarColor
    /// Stored on the baby only; the retired backend never had it, so it isn't encoded.
    public let nightWindow: NightWindow

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(name, forKey: .name)
        try container.encode(birthDate, forKey: .birthDate)
        try container.encode(dueDate, forKey: .dueDate)
        try container.encode(avatarColor, forKey: .avatarColor)
    }

    private enum CodingKeys: String, CodingKey {
        case name, birthDate, dueDate, avatarColor
    }

    public init(
        name: String, birthDate: String, dueDate: String?, avatarColor: AvatarColor, nightWindow: NightWindow = .default
    ) {
        self.name = name
        self.birthDate = birthDate
        self.dueDate = dueDate
        self.avatarColor = avatarColor
        self.nightWindow = nightWindow
    }
}
