import Foundation
import Testing
@testable import BabyTabs

private let babyId = UUID(uuidString: "5C3D0F7E-2A4B-4C1D-8E9F-0A1B2C3D4E5F")!
private let babyPath = "/api/v1/babies/5c3d0f7e-2a4b-4c1d-8e9f-0a1b2c3d4e5f"
private let weightJSON = #"{"id":"6f1c2b3a-0000-4000-8000-000000000001","measuredOn":"2026-07-15","grams":4100,"notes":null,"loggedByName":"Ada"}"#
private let historyJSON = #"[{"date":"2026-07-01","totalMinutes":0},{"date":"2026-07-02","totalMinutes":65}]"#

private func query(_ request: URLRequest?) -> [String: String] {
    let items = request?.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems ?? []
    return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
}

@Suite(.timeLimit(.minutes(1)))
struct ChartsAPITests {
    // MARK: Requests

    @Test func weightsGetsTheBabysList() async throws {
        let stub = Stub(routes: ["\(babyPath)/weights": .json("[\(weightJSON)]")])
        let weights = try await stub.client().weights(babyId: babyId)
        let request = try #require(stub.requests(to: "\(babyPath)/weights").first)
        #expect(request.httpMethod == "GET")
        #expect(request.value(forHTTPHeaderField: "X-CSRF-TOKEN") == nil)
        #expect(weights == [Weight(id: "6f1c2b3a-0000-4000-8000-000000000001", measuredOn: "2026-07-15", grams: 4100, notes: nil, loggedByName: "Ada")])
    }

    @Test func logWeightPostsDateGramsAndANullNote() async throws {
        let stub = Stub(routes: ["\(babyPath)/weights": .json(weightJSON)])
        let saved = try await stub.client().logWeight(babyId: babyId, measuredOn: "2026-07-15", grams: 4100)
        let request = try #require(stub.requests(to: "\(babyPath)/weights").first)
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "X-CSRF-TOKEN") == "csrf-1")
        let sent = try #require(try JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any])
        #expect(Set(sent.keys) == ["measuredOn", "grams", "notes"])
        #expect(sent["measuredOn"] as? String == "2026-07-15")
        #expect(sent["grams"] as? Int == 4100)
        #expect(sent["notes"] is NSNull)
        #expect(saved.grams == 4100)
    }

    @Test func breastfeedingHistoryAsksForTheRangeEndingOnTheDate() async throws {
        let stub = Stub(routes: ["\(babyPath)/feeds/breast/history": .json(historyJSON)])
        let days = try await stub.client().breastfeedingHistory(babyId: babyId, endDate: "2026-07-02", days: .thirty)
        let request = try #require(stub.requests(to: "\(babyPath)/feeds/breast/history").first)
        #expect(request.httpMethod == "GET")
        #expect(query(request) == ["endDate": "2026-07-02", "days": "30"])
        #expect(days == [DailyDuration(date: "2026-07-01", totalMinutes: 0), DailyDuration(date: "2026-07-02", totalMinutes: 65)])
    }

    @Test func sleepHistoryAsksForTheRangeEndingOnTheDate() async throws {
        let stub = Stub(routes: ["\(babyPath)/sleep/history": .json(historyJSON)])
        let days = try await stub.client().sleepHistory(babyId: babyId, endDate: "2026-07-02", days: .seven)
        let request = try #require(stub.requests(to: "\(babyPath)/sleep/history").first)
        #expect(request.httpMethod == "GET")
        #expect(query(request) == ["endDate": "2026-07-02", "days": "7"])
        #expect(days.count == 2 && days[1].totalMinutes == 65)
    }

    // MARK: Errors

    @Test func gramsOutOfRangeHasItsOwnMessage() async throws {
        let stub = Stub(routes: [
            "\(babyPath)/weights": .problem(status: 422, errors: ["grams": ["grams must be between 200 and 30000."]]),
        ])
        await #expect(throws: APIError.self) { try await stub.client().logWeight(babyId: babyId, measuredOn: "2026-07-15", grams: 50) }
        let error = APIError.validation(fieldErrors: ["grams": ["grams must be between 200 and 30000."]], detail: nil)
        #expect(FlowError.logWeight(error) == .weightOutOfRange)
        #expect(FlowError.weightOutOfRange.message != nil)
    }

    @Test func measuredOnOutOfRangeHasItsOwnMessage() {
        let error = APIError.validation(fieldErrors: ["measuredOn": ["measuredOn must be between the baby's birth date and today."]], detail: nil)
        #expect(FlowError.logWeight(error) == .weightDateOutOfRange)
        #expect(FlowError.weightDateOutOfRange.message != nil)
    }

    @Test func logWeightKeepsTheGeneralCases() {
        #expect(FlowError.logWeight(APIError.unreachable(.notConnectedToInternet)) == .unreachable)
        #expect(FlowError.logWeight(APIError.server(status: 502)) == .failed(status: 502))
        #expect(FlowError.logWeight(APIError.signedOut) == .signedOut)
        #expect(FlowError.logWeight(APIError.validation(fieldErrors: [:], detail: nil)) == .failed(status: nil))
    }
}
