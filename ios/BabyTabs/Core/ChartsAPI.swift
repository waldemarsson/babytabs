import Foundation

// The Charts reads and the weight write (PWA `lib/weights.ts`, `breastfeeding.ts`, `sleep.ts`).

/// `POST /babies/{id}/weights`; `notes` is sent as an explicit null, like the PWA.
private nonisolated struct LogWeightRequest: Encodable, Sendable {
    let measuredOn: String
    let grams: Int
    let notes: String?

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(measuredOn, forKey: .measuredOn)
        try container.encode(grams, forKey: .grams)
        try container.encode(notes, forKey: .notes)
    }

    private enum CodingKeys: String, CodingKey { case measuredOn, grams, notes }
}

private extension UUID {
    var path: String { uuidString.lowercased() }
}

extension APIClient {
    /// Oldest first (`ORDER BY StartTime, CreatedAt, Id`).
    func weights(babyId: UUID) async throws -> [Weight] {
        try await request(.get, "/babies/\(babyId.path)/weights")
    }

    /// 422 on `grams` outside 200–30000, on `measuredOn` before birth or after today.
    func logWeight(babyId: UUID, measuredOn: String, grams: Int) async throws -> Weight {
        try await request(.post, "/babies/\(babyId.path)/weights", body: LogWeightRequest(measuredOn: measuredOn, grams: grams, notes: nil))
    }

    /// One total per Stockholm day, oldest first, `days` of them ending on `endDate`.
    func breastfeedingHistory(babyId: UUID, endDate: String, days: HistoryDays) async throws -> [DailyDuration] {
        try await request(.get, "/babies/\(babyId.path)/feeds/breast/history", query: Self.historyQuery(endDate, days))
    }

    func sleepHistory(babyId: UUID, endDate: String, days: HistoryDays) async throws -> [DailyDuration] {
        try await request(.get, "/babies/\(babyId.path)/sleep/history", query: Self.historyQuery(endDate, days))
    }

    private static func historyQuery(_ endDate: String, _ days: HistoryDays) -> [URLQueryItem] {
        [URLQueryItem(name: "endDate", value: endDate), URLQueryItem(name: "days", value: String(days.rawValue))]
    }
}

extension FlowError {
    static func logWeight(_ error: any Error) -> FlowError {
        if case .validation(let fields, _) = error as? APIError {
            if fields["grams"] != nil { return .weightOutOfRange }
            if fields["measuredOn"] != nil { return .weightDateOutOfRange }
        }
        return general(error)
    }
}

/// The Charts calls as the screens make them: a 401 signs out, anything else is mapped to what
/// the screen shows.
extension AppSession {
    func weights(babyId: UUID) async throws(FlowError) -> [Weight] {
        try await authenticated(FlowError.general) { try await $0.weights(babyId: babyId) }
    }

    func logWeight(babyId: UUID, measuredOn: String, grams: Int) async throws(FlowError) -> Weight {
        try await authenticated(FlowError.logWeight) { try await $0.logWeight(babyId: babyId, measuredOn: measuredOn, grams: grams) }
    }

    func breastfeedingHistory(babyId: UUID, endDate: String, days: HistoryDays) async throws(FlowError) -> [DailyDuration] {
        try await authenticated(FlowError.general) { try await $0.breastfeedingHistory(babyId: babyId, endDate: endDate, days: days) }
    }

    func sleepHistory(babyId: UUID, endDate: String, days: HistoryDays) async throws(FlowError) -> [DailyDuration] {
        try await authenticated(FlowError.general) { try await $0.sleepHistory(babyId: babyId, endDate: endDate, days: days) }
    }
}
