import Foundation

/// `GET/PATCH /auth/me` and `POST /auth/verify`: the signed-in user.
nonisolated struct Me: Decodable, Sendable, Equatable {
    let id: UUID
    let email: String
    /// `nil` until the name step of onboarding.
    let name: String?
    let language: String
    /// `nil` until the user creates or joins a household.
    let household: HouseholdSummary?
}

nonisolated struct HouseholdSummary: Decodable, Sendable, Equatable {
    let id: UUID
    let memberCount: Int
    let babyCount: Int
}

/// The parts of `HouseholdResponse` the app reads so far; unknown fields are ignored.
nonisolated struct Household: Decodable, Sendable, Equatable {
    let id: UUID
    var inviteCode: String
    /// Oldest first, so the newest baby is the last.
    let babies: [Baby]
    /// Oldest first; the Settings household screen's list.
    var members: [HouseholdMember] = []
    /// `nil` when missing or undecodable: "not yet known", which never hides a tile or warns.
    var preferences: HouseholdPreferences? = nil
}

extension Household {
    private enum CodingKeys: String, CodingKey { case id, inviteCode, babies, members, preferences }

    nonisolated init(from decoder: any Decoder) throws {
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

nonisolated struct Baby: Decodable, Sendable, Equatable {
    let id: UUID
    let name: String
    /// `yyyy-MM-dd`.
    let birthDate: String
    let avatarColor: AvatarColor
    /// `yyyy-MM-dd`. Only `GET/PATCH /babies/{id}` carry it; the household's baby list leaves it out.
    var dueDate: String? = nil
}

nonisolated struct HouseholdMember: Decodable, Sendable, Equatable {
    let userId: UUID
    /// `nil` until the member finishes the name step.
    let name: String?
    let isAdmin: Bool
    let joinedAt: Date
}

nonisolated enum AvatarColor: String, Codable, Sendable, CaseIterable {
    case sage, peach, blue, lavender
}

/// `POST /babies`. `dueDate` is encoded even when `nil`: the backend reads a missing and a null
/// due date the same, and an explicit null says "none" on purpose.
nonisolated struct NewBaby: Encodable, Sendable, Equatable {
    let name: String
    let birthDate: String
    let dueDate: String?
    let avatarColor: AvatarColor

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(name, forKey: .name)
        try container.encode(birthDate, forKey: .birthDate)
        try container.encode(dueDate, forKey: .dueDate)
        try container.encode(avatarColor, forKey: .avatarColor)
    }

    private enum CodingKeys: String, CodingKey {
        case name, birthDate, dueDate, avatarColor
    }
}
