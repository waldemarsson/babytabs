import Foundation

// I8b: the leap-mark calls (PWA `lib/leaps.ts`). The server stores caregiver marks and nothing
// else; every unmarked leap derives from the baby's age in `LeapSchedule`.

/// One caregiver mark against one leap, as the backend returns it.
nonisolated struct LeapMarkRecord: Decodable, Sendable, Equatable {
    let leapNumber: Int
    let mark: LeapMark
    let markedAt: Date
    let markedByName: String?
}

extension APIClient {
    private struct Marks: Decodable, Sendable { let marks: [LeapMarkRecord] }
    private struct SetMark: Encodable, Sendable { let mark: LeapMark }

    func leapMarks(babyId: UUID) async throws -> [LeapMarkRecord] {
        try await request(.get, "/babies/\(babyId.uuidString.lowercased())/leaps", as: Marks.self).marks
    }

    /// Records or replaces the mark on one leap.
    func setLeapMark(babyId: UUID, leapNumber: Int, mark: LeapMark) async throws {
        try await send(.put, "/babies/\(babyId.uuidString.lowercased())/leaps/\(leapNumber)", body: SetMark(mark: mark))
    }

    /// Returns a leap to its age-derived status; idempotent server-side.
    func clearLeapMark(babyId: UUID, leapNumber: Int) async throws {
        try await send(.delete, "/babies/\(babyId.uuidString.lowercased())/leaps/\(leapNumber)")
    }
}

extension AppSession {
    // `FlowError.settings`: a 404 (baby removed elsewhere) shows the server's message on the screen
    // instead of re-routing.
    func leapMarks(babyId: UUID) async throws(FlowError) -> [LeapMarkRecord] {
        try await authenticated(FlowError.settings) { try await $0.leapMarks(babyId: babyId) }
    }

    func setLeapMark(babyId: UUID, leapNumber: Int, mark: LeapMark) async throws(FlowError) {
        try await authenticated(FlowError.settings) { try await $0.setLeapMark(babyId: babyId, leapNumber: leapNumber, mark: mark) }
    }

    func clearLeapMark(babyId: UUID, leapNumber: Int) async throws(FlowError) {
        try await authenticated(FlowError.settings) { try await $0.clearLeapMark(babyId: babyId, leapNumber: leapNumber) }
    }
}
