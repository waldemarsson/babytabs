import Foundation
import Testing
@testable import BabyTabs

private let babyId = UUID(uuidString: "5c3d0f7e-2a4b-4c1d-8e9f-0a1b2c3d4e5f")!
private let leapsPath = "/api/v1/babies/\(babyId.uuidString.lowercased())/leaps"
private let marksJSON = #"""
{"marks":[{"leapNumber":1,"mark":"inProgress","markedAt":"2026-08-01T08:30:00.123+00:00","markedByName":"Ann"},
          {"leapNumber":2,"mark":"completed","markedAt":"2026-09-01T10:00:00+00:00","markedByName":null}]}
"""#
private let markJSON = #"{"leapNumber":1,"mark":"completed","markedAt":"2026-08-01T08:30:00Z","markedByName":"Ann"}"#

private func body(_ request: URLRequest?) -> [String: Any]? {
    (try? JSONSerialization.jsonObject(with: request?.httpBody ?? Data())) as? [String: Any]
}

// AC3: the leap-mark calls (PWA `lib/leaps.ts`).
@Suite(.timeLimit(.minutes(1)))
struct LeapsAPITests {
    @Test func getDecodesEveryMark() async throws {
        let stub = Stub(routes: [leapsPath: .json(marksJSON)])
        let marks = try await stub.client().leapMarks(babyId: babyId)
        #expect(marks.map(\.leapNumber) == [1, 2])
        #expect(marks.map(\.mark) == [.inProgress, .completed])
        #expect(marks.map(\.markedByName) == ["Ann", nil])
        #expect(marks.first?.markedAt == APIDate.parse("2026-08-01T08:30:00.123Z"))
        #expect(stub.requests(to: leapsPath).first?.httpMethod == "GET")
    }

    @Test(arguments: [(LeapMark.inProgress, "inProgress"), (.completed, "completed")])
    func putSendsTheMark(_ mark: LeapMark, _ wire: String) async throws {
        let stub = Stub(routes: ["\(leapsPath)/1": .json(markJSON)])
        try await stub.client().setLeapMark(babyId: babyId, leapNumber: 1, mark: mark)
        let request = try #require(stub.requests(to: "\(leapsPath)/1").first)
        #expect(request.httpMethod == "PUT")
        #expect(request.value(forHTTPHeaderField: "X-CSRF-TOKEN") == "csrf-1")
        #expect(body(request)?["mark"] as? String == wire)
        #expect(body(request)?.count == 1)
    }

    @Test func deleteClearsTheMarkOn204() async throws {
        let stub = Stub(routes: ["\(leapsPath)/3": Reply(status: 204)])
        try await stub.client().clearLeapMark(babyId: babyId, leapNumber: 3)
        let request = try #require(stub.requests(to: "\(leapsPath)/3").first)
        #expect(request.httpMethod == "DELETE")
        #expect(request.value(forHTTPHeaderField: "X-CSRF-TOKEN") == "csrf-1")
    }

    @Test func aFailedReadThrows() async throws {
        let stub = Stub(routes: [leapsPath: .problem(status: 404, detail: "Baby not found.")])
        await #expect(throws: APIError.self) { try await stub.client().leapMarks(babyId: babyId) }
    }
}
