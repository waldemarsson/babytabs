import Foundation

/// The Today screen's two reads. Callers pass both the same Stockholm `date`, so the diaper tally
/// and the timeline can never describe different days.
extension APIClient {
    func today(babyId: UUID, date: String) async throws -> TodayResponse {
        try await request(.get, "/babies/\(babyId.uuidString.lowercased())/today", query: [URLQueryItem(name: "date", value: date)])
    }

    func events(babyId: UUID, date: String) async throws -> [EventResponse] {
        try await request(.get, "/babies/\(babyId.uuidString.lowercased())/events", query: [URLQueryItem(name: "date", value: date)])
    }
}
