import Foundation

// The I4 write endpoints (PWA `lib/sleep.ts`, `bottles.ts`, `diapers.ts`, `vitamin-d.ts`). Each
// answers with the written `EventResponse`.

/// One of the diaper screen's seven tiles (PWA `lib/diapers.ts`): pee, poop or both in a size, or
/// empty without one.
nonisolated struct DiaperOption: Hashable, Sendable {
    var type: DiaperType
    var size: DiaperSize?

    static let all = [
        DiaperOption(type: .pee, size: .small), DiaperOption(type: .pee, size: .large),
        DiaperOption(type: .poop, size: .small), DiaperOption(type: .poop, size: .large),
        DiaperOption(type: .both, size: .small), DiaperOption(type: .both, size: .large),
        DiaperOption(type: .empty, size: nil),
    ]
}

/// `POST /babies/{id}/diapers` without `changedAt`: the server's clock decides when.
nonisolated struct DiaperRequest: Encodable, Equatable, Sendable {
    var pee: Bool
    var poop: Bool
    var size: DiaperSize?
    var notes: String?

    init(option: DiaperOption, notes: String?) {
        pee = option.type == .pee || option.type == .both
        poop = option.type == .poop || option.type == .both
        size = option.type == .empty ? nil : option.size
        self.notes = notes
    }
}

private nonisolated struct BottleRequest: Encodable, Sendable {
    var amountMl: Int
}

private extension UUID {
    var path: String { uuidString.lowercased() }
}

private nonisolated struct StartTimeEdit: Encodable, Sendable {
    var startTime: Date
}

extension APIClient {
    /// 409 while a sleep already runs for the baby.
    func startSleep(babyId: UUID) async throws -> EventResponse {
        try await request(.post, "/babies/\(babyId.path)/sleep/start")
    }

    /// 409 when already stopped, 404 when deleted.
    func stopSleep(eventId: String) async throws -> EventResponse {
        try await request(.post, "/events/\(eventId)/sleep/stop")
    }

    /// 422 `startTime` in the future or before the baby's birth date.
    func editSleepStart(eventId: String, startTime: Date) async throws -> EventResponse {
        try await request(.patch, "/events/\(eventId)", body: StartTimeEdit(startTime: startTime))
    }

    /// No `fedAt`: the server's clock decides when.
    func logBottle(babyId: UUID, amountMl: Int) async throws -> EventResponse {
        try await request(.post, "/babies/\(babyId.path)/feeds/bottle", body: BottleRequest(amountMl: amountMl))
    }

    func logDiaper(babyId: UUID, _ option: DiaperOption, notes: String?) async throws -> EventResponse {
        try await request(.post, "/babies/\(babyId.path)/diapers", body: DiaperRequest(option: option, notes: notes))
    }

    /// The dose and its time are the server's; 409 when today's is already logged.
    func logVitaminD(babyId: UUID) async throws -> EventResponse {
        try await request(.post, "/babies/\(babyId.path)/vitamin-d")
    }
}

extension FlowError {
    static func startSleep(_ error: any Error) -> FlowError {
        if case .http(status: 409, _) = error as? APIError { return .sleepAlreadyRunning }
        return general(error)
    }

    static func stopSleep(_ error: any Error) -> FlowError {
        switch error as? APIError {
        case .http(status: 409, _): .sleepAlreadyStopped
        case .http(status: 404, _): .sleepGone
        default: general(error)
        }
    }

    /// Both start-time rules answer 422 on `startTime`; only the future one says "future".
    static func editSleepStart(_ error: any Error) -> FlowError {
        switch error as? APIError {
        case .validation(let fields, _):
            guard let messages = fields["startTime"] else { return general(error) }
            return messages.contains { $0.contains("future") } ? .startInFuture : .startBeforeBirth
        case .http(status: 404, _): return .sleepGone
        default: return general(error)
        }
    }

    /// Unreachable from the screen, which only saves a positive amount.
    static func logBottle(_ error: any Error) -> FlowError {
        if case .validation(let fields, _) = error as? APIError, fields["amountMl"] != nil { return .amountTooSmall }
        return general(error)
    }

    static func logVitaminD(_ error: any Error) -> FlowError {
        if case .http(status: 409, _) = error as? APIError { return .doseAlreadyLogged }
        return general(error)
    }
}

/// The writes as the screens call them: a 401 signs out like every authenticated call, anything
/// else is mapped to what the screen shows.
extension AppSession {
    func startSleep(babyId: UUID) async throws(FlowError) -> EventResponse {
        try await authenticated(FlowError.startSleep) { try await $0.startSleep(babyId: babyId) }
    }

    func stopSleep(eventId: String) async throws(FlowError) -> EventResponse {
        try await authenticated(FlowError.stopSleep) { try await $0.stopSleep(eventId: eventId) }
    }

    func editSleepStart(eventId: String, startTime: Date) async throws(FlowError) -> EventResponse {
        try await authenticated(FlowError.editSleepStart) { try await $0.editSleepStart(eventId: eventId, startTime: startTime) }
    }

    func logBottle(babyId: UUID, amountMl: Int) async throws(FlowError) -> EventResponse {
        try await authenticated(FlowError.logBottle) { try await $0.logBottle(babyId: babyId, amountMl: amountMl) }
    }

    func logDiaper(babyId: UUID, _ option: DiaperOption, notes: String?) async throws(FlowError) -> EventResponse {
        try await authenticated(FlowError.general) { try await $0.logDiaper(babyId: babyId, option, notes: notes) }
    }

    func logVitaminD(babyId: UUID) async throws(FlowError) -> EventResponse {
        try await authenticated(FlowError.logVitaminD) { try await $0.logVitaminD(babyId: babyId) }
    }
}
