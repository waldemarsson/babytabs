import Foundation

// I8: the Settings calls (PWA `lib/households.ts` and `lib/babies.ts`).

extension APIClient {
    private struct EmptyBody: Encodable, Sendable {}
    private struct InviteCode: Decodable, Sendable { let inviteCode: String }

    func rotateInviteCode() async throws -> String {
        try await request(.post, "/households/invite", body: EmptyBody(), as: InviteCode.self).inviteCode
    }

    /// The server promotes the earliest remaining member when an admin leaves.
    func leaveHousehold() async throws {
        try await send(.post, "/households/leave", body: EmptyBody())
    }

    func removeMember(userId: UUID) async throws {
        try await send(.delete, "/households/members/\(userId.uuidString.lowercased())")
    }

    /// Only for an admin who is the sole member; the server answers 409 otherwise.
    func deleteHousehold() async throws {
        try await send(.delete, "/households")
    }

    /// A whole replace: the full set on every call, last write wins.
    func savePreferences(_ preferences: HouseholdPreferences) async throws -> Household {
        try await request(.put, "/households/current/preferences", body: preferences)
    }

    /// The one read that carries the due date.
    func baby(id: UUID) async throws -> Baby {
        try await request(.get, "/babies/\(id.uuidString.lowercased())")
    }

    /// A whole-profile replace: `NewBaby` encodes a cleared due date as an explicit null.
    func updateBaby(id: UUID, _ baby: NewBaby) async throws {
        try await send(.patch, "/babies/\(id.uuidString.lowercased())", body: baby)
    }

    func removeBaby(id: UUID) async throws {
        try await send(.delete, "/babies/\(id.uuidString.lowercased())")
    }
}

extension FlowError {
    /// A household or account action the server refused: its own message, shown under the section
    /// (the PWA shows it too). Never `.conflict`, so `authenticated` keeps the screen instead of
    /// re-routing on a 409 such as "Delete is only available when you're the sole member".
    static func settings(_ error: any Error) -> FlowError {
        switch error as? APIError {
        case .validation(let fields, let detail):
            if let message = fields.sorted(by: { $0.key < $1.key }).first?.value.first ?? detail { return .rejected(message) }
            return general(error)
        case .http(let status, let detail) where [403, 404, 409].contains(status):
            return detail.map(FlowError.rejected) ?? .failed(status: status)
        default:
            return general(error)
        }
    }

    /// The baby form keeps onboarding's localized date messages.
    static func settingsBaby(_ error: any Error) -> FlowError {
        if case .validation(let fields, _) = error as? APIError, fields["dueDate"] != nil || fields["birthDate"] != nil {
            return addBaby(error)
        }
        return settings(error)
    }
}

extension AppSession {
    func updateAccount(name: String, language code: String) async throws(FlowError) {
        adopt(try await authenticated(FlowError.settings) { try await $0.updateMe(name: name, language: code) })
    }

    func rotateInviteCode() async throws(FlowError) -> String {
        try await authenticated(FlowError.settings) { try await $0.rotateInviteCode() }
    }

    func removeMember(userId: UUID) async throws(FlowError) {
        try await authenticated(FlowError.settings) { try await $0.removeMember(userId: userId) }
    }

    /// Ends on onboarding's household step, from a fresh `/auth/me`.
    func leaveHousehold() async throws(FlowError) {
        try await authenticated(FlowError.settings) { try await $0.leaveHousehold() }
        try await reroute()
    }

    /// Ends on onboarding's household step, from a fresh `/auth/me`.
    func deleteHousehold() async throws(FlowError) {
        try await authenticated(FlowError.settings) { try await $0.deleteHousehold() }
        try await reroute()
    }

    func savePreferences(_ preferences: HouseholdPreferences) async throws(FlowError) -> Household {
        try await authenticated(FlowError.settings) { try await $0.savePreferences(preferences) }
    }

    func baby(id: UUID) async throws(FlowError) -> Baby {
        try await authenticated(FlowError.settings) { try await $0.baby(id: id) }
    }

    func addSettingsBaby(_ baby: NewBaby) async throws(FlowError) {
        try await authenticated(FlowError.settingsBaby) { try await $0.addBaby(baby) }
    }

    func updateBaby(id: UUID, _ baby: NewBaby) async throws(FlowError) {
        try await authenticated(FlowError.settingsBaby) { try await $0.updateBaby(id: id, baby) }
    }

    /// Removing the last baby re-routes to "Add your baby" (`OnboardingRules.route`, babyCount 0).
    func removeBaby(id: UUID) async throws(FlowError) {
        try await authenticated(FlowError.settings) { try await $0.removeBaby(id: id) }
        try await reroute()
    }
}
