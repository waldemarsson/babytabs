import Foundation

// I6: `PATCH /events/{eventId}` and `DELETE /events/{eventId}` (PWA `lib/events.ts` `editEvent`,
// `deleteEvent`).

/// `PATCH /events/{eventId}`. Every field is optional and a `nil` one is left out of the body, so
/// the server leaves it unchanged (`docs/architecture.md` "PATCH partial-update semantics");
/// `notes: ""` clears the note. Which fields a kind accepts is the edit screens' business.
nonisolated struct EventEdit: Encodable, Equatable, Sendable {
    var startTime: Date?
    var endTime: Date?
    var notes: String?
    var pee: Bool?
    var poop: Bool?
    var size: DiaperSize?
    var amountMl: Int?
    /// Replaces a completed breastfeed's segments wholesale.
    var segments: [BreastSegment]?

    var isEmpty: Bool { self == EventEdit() }
}

extension APIClient {
    func editEvent(eventId: String, _ edit: EventEdit) async throws -> EventResponse {
        try await request(.patch, "/events/\(eventId)", body: edit)
    }

    /// 204; 404 when it is already gone.
    func deleteEvent(eventId: String) async throws {
        try await send(.delete, "/events/\(eventId)")
    }
}

extension FlowError {
    /// A sleep's start keeps the running-sleep screen's localized messages; any other rejected
    /// field shows the server's own message, as the PWA does (spec A6).
    static func editEvent(_ error: any Error) -> FlowError {
        switch error as? APIError {
        case .validation(let fields, let detail):
            if fields["startTime"] != nil { return editSleepStart(error) }
            if let message = fields.sorted(by: { $0.key < $1.key }).first?.value.first ?? detail { return .rejected(message) }
            return general(error)
        case .http(status: 404, _): return .eventGone
        default: return general(error)
        }
    }

    static func deleteEvent(_ error: any Error) -> FlowError {
        if case .http(status: 404, _) = error as? APIError { return .eventGone }
        return general(error)
    }
}

extension AppSession {
    func editEvent(eventId: String, _ edit: EventEdit) async throws(FlowError) -> EventResponse {
        try await authenticated(FlowError.editEvent) { try await $0.editEvent(eventId: eventId, edit) }
    }

    /// Already gone counts as deleted.
    func deleteEvent(eventId: String) async throws(FlowError) {
        do throws(FlowError) {
            try await authenticated(FlowError.deleteEvent) { try await $0.deleteEvent(eventId: eventId) }
        } catch .eventGone {
            return
        }
    }
}
