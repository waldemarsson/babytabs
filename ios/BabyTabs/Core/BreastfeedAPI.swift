import Foundation

// The I5 breastfeed endpoints (PWA `lib/breastfeed.ts`, `backend/BabyTabs.Api/Feeds/BreastEndpoints.cs`).

/// `BreastSessionResponse`: a running or paused session as the server tracks it. The minutes are
/// closed segments only; the open one runs from `currentSideStartedAt`, which is `nil` while paused.
nonisolated struct BreastSession: Decodable, Sendable, Equatable {
    var eventId: String
    var isActive: Bool
    var leftMinutes: Int
    var rightMinutes: Int
    var currentSide: BreastSide?
    var currentSideStartedAt: Date?
    var isPaused: Bool
}

private nonisolated struct BreastRecommendationDTO: Decodable, Sendable {
    var side: BreastSide?
}

private nonisolated struct StartBreastRequest: Encodable, Sendable {
    var side: BreastSide
}

/// The PWA posts `{}` to the session actions; the server reads no body.
private nonisolated struct EmptyBody: Encodable, Sendable {}

extension APIClient {
    func breastRecommendation(babyId: UUID) async throws -> BreastSide? {
        try await request(.get, "/babies/\(babyId.uuidString.lowercased())/feeds/breast/recommendation", as: BreastRecommendationDTO.self).side
    }

    /// 409 while a session already runs for the baby.
    func startBreastfeed(babyId: UUID, side: BreastSide) async throws -> BreastSession {
        try await request(.post, "/babies/\(babyId.uuidString.lowercased())/feeds/breast/start", body: StartBreastRequest(side: side))
    }

    /// `action` is `switch`, `pause` or `resume`: 409 when the session's state doesn't allow it, 404
    /// when deleted.
    func breastfeedAction(_ action: BreastfeedAction, eventId: String) async throws -> BreastSession {
        try await request(.post, "/events/\(eventId)/feeds/breast/\(action.rawValue)", body: EmptyBody())
    }

    /// 409 when already finished, 404 when deleted.
    func finishBreastfeed(eventId: String) async throws -> EventResponse {
        try await request(.post, "/events/\(eventId)/feeds/breast/finish", body: EmptyBody())
    }
}

nonisolated enum BreastfeedAction: String, Sendable {
    case `switch`, pause, resume
}

extension FlowError {
    static func startBreastfeed(_ error: any Error) -> FlowError {
        if case .http(status: 409, _) = error as? APIError { return .breastfeedAlreadyRunning }
        return general(error)
    }

    static func breastfeedAction(_ error: any Error) -> FlowError {
        switch error as? APIError {
        case .http(status: 409, _): .breastfeedChanged
        case .http(status: 404, _): .breastfeedGone
        default: general(error)
        }
    }

    static func finishBreastfeed(_ error: any Error) -> FlowError {
        switch error as? APIError {
        case .http(status: 409, _), .http(status: 404, _): .breastfeedGone
        default: general(error)
        }
    }
}

extension AppSession {
    func breastRecommendation(babyId: UUID) async throws(FlowError) -> BreastSide? {
        try await authenticated(FlowError.general) { try await $0.breastRecommendation(babyId: babyId) }
    }

    func startBreastfeed(babyId: UUID, side: BreastSide) async throws(FlowError) -> BreastSession {
        try await authenticated(FlowError.startBreastfeed) { try await $0.startBreastfeed(babyId: babyId, side: side) }
    }

    func breastfeedAction(_ action: BreastfeedAction, eventId: String) async throws(FlowError) -> BreastSession {
        try await authenticated(FlowError.breastfeedAction) { try await $0.breastfeedAction(action, eventId: eventId) }
    }

    func finishBreastfeed(eventId: String) async throws(FlowError) -> EventResponse {
        try await authenticated(FlowError.finishBreastfeed) { try await $0.finishBreastfeed(eventId: eventId) }
    }
}
