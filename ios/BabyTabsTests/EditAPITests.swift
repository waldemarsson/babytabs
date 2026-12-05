import Foundation
import Testing
@testable import BabyTabs

private let eventId = "44444444-4444-4444-4444-444444444444"
private let eventPath = "/api/v1/events/\(eventId)"

private let breastfeedJSON = #"{"id":"\#(eventId)","type":"breast","startTime":"2026-07-30T12:05:00+00:00","endTime":"2026-07-30T12:35:00+00:00","notes":"sleepy","detail":{"kind":"breastfeed","durationMinutes":25,"leftMinutes":10,"rightMinutes":15,"isActive":false,"segments":[{"side":"left","startedAt":"2026-07-30T12:05:00.25+00:00","endedAt":"2026-07-30T12:15:00+00:00"},{"side":"right","startedAt":"2026-07-30T12:20:00+00:00","endedAt":null}]},"loggedByName":"Ada"}"#
private let bottleJSON = #"{"id":"\#(eventId)","type":"bottle","startTime":"2026-07-30T12:05:00+00:00","endTime":"2026-07-30T12:05:00+00:00","notes":null,"detail":{"kind":"bottle","amountMl":120},"loggedByName":"Ada"}"#

private func body(_ request: URLRequest?) -> [String: Any]? {
    (try? JSONSerialization.jsonObject(with: request?.httpBody ?? Data())) as? [String: Any]
}

private func d(_ value: String) -> Date { APIDate.parse(value)! }

@Suite(.timeLimit(.minutes(1)))
struct EditAPITests {
    // MARK: Decoding

    @Test func anEventDecodesItsNotesAndBreastfeedSegments() async throws {
        let stub = Stub(routes: [eventPath: .json(breastfeedJSON)])
        let event = try await stub.client().editEvent(eventId: eventId, EventEdit(notes: "x"))
        #expect(event.notes == "sleepy")
        #expect(event.segments == [
            BreastSegment(side: .left, startedAt: d("2026-07-30T12:05:00.25Z"), endedAt: d("2026-07-30T12:15:00Z")),
            BreastSegment(side: .right, startedAt: d("2026-07-30T12:20:00Z"), endedAt: nil),
        ])
        #expect(event.detail == .breastfeed(durationMinutes: 25, leftMinutes: 10, rightMinutes: 15, isActive: false))
    }

    @Test func otherKindsHaveNoSegmentsAndANullNote() async throws {
        let stub = Stub(routes: [eventPath: .json(bottleJSON)])
        let event = try await stub.client().editEvent(eventId: eventId, EventEdit(amountMl: 120))
        #expect(event.notes == nil && event.segments == nil)
    }

    // MARK: Request shapes

    @Test func editPatchesOnlyTheGivenFields() async throws {
        let stub = Stub(routes: [eventPath: .json(bottleJSON)])
        _ = try await stub.client().editEvent(eventId: eventId, EventEdit(amountMl: 120))
        let request = try #require(stub.requests(to: eventPath).first)
        #expect(request.httpMethod == "PATCH")
        #expect(request.value(forHTTPHeaderField: "X-CSRF-TOKEN") == "csrf-1")
        let sent = try #require(body(request))
        #expect(Set(sent.keys) == ["amountMl"])
        #expect(sent["amountMl"] as? Int == 120)
    }

    @Test func anEmptyNoteIsSentToClearIt() async throws {
        let stub = Stub(routes: [eventPath: .json(bottleJSON)])
        _ = try await stub.client().editEvent(eventId: eventId, EventEdit(notes: ""))
        let sent = try #require(body(stub.requests(to: eventPath).first))
        #expect(Set(sent.keys) == ["notes"])
        #expect(sent["notes"] as? String == "")
    }

    @Test func segmentsAreSentWithSideAndBothTimes() async throws {
        let stub = Stub(routes: [eventPath: .json(breastfeedJSON)])
        let segment = BreastSegment(side: .right, startedAt: d("2026-07-30T12:05:00Z"), endedAt: d("2026-07-30T12:15:00Z"))
        _ = try await stub.client().editEvent(eventId: eventId, EventEdit(segments: [segment]))
        let sent = try #require(body(stub.requests(to: eventPath).first))
        #expect(Set(sent.keys) == ["segments"])
        let rows = try #require(sent["segments"] as? [[String: Any]])
        #expect(rows.count == 1)
        #expect(rows[0]["side"] as? String == "right")
        #expect((rows[0]["startedAt"] as? String).flatMap(APIDate.parse) == segment.startedAt)
        #expect((rows[0]["endedAt"] as? String).flatMap(APIDate.parse) == segment.endedAt)
    }

    @Test func deleteSendsADeleteAndAccepts204() async throws {
        let stub = Stub(routes: [eventPath: Reply(status: 204)])
        try await stub.client().deleteEvent(eventId: eventId)
        let request = try #require(stub.requests(to: eventPath).first)
        #expect(request.httpMethod == "DELETE")
        #expect(request.value(forHTTPHeaderField: "X-CSRF-TOKEN") == "csrf-1")
    }

    // MARK: Errors

    @Test func editErrorsMapForTheSheet() {
        let gone = APIError.http(status: 404, detail: nil)
        #expect(FlowError.editEvent(gone) == .eventGone)
        let future = APIError.validation(fieldErrors: ["startTime": ["startTime must not be in the future."]], detail: nil)
        #expect(FlowError.editEvent(future) == .startInFuture)
        let birth = APIError.validation(fieldErrors: ["startTime": ["startTime must fall between the baby's birth date and today."]], detail: nil)
        #expect(FlowError.editEvent(birth) == .startBeforeBirth)
        let range = APIError.validation(fieldErrors: ["segments": ["segments[0] must fall between the baby's birth date and today."]], detail: nil)
        #expect(FlowError.editEvent(range) == .rejected("segments[0] must fall between the baby's birth date and today."))
        #expect(FlowError.editEvent(APIError.server(status: 503)) == .failed(status: 503))
        #expect(FlowError.editEvent(APIError.signedOut) == .signedOut)
    }

    @MainActor @Test func aDeletedEventCountsAsDeleted() async throws {
        let stub = Stub(routes: [eventPath: .problem(status: 404, detail: "Event was not found.")])
        let defaults = UserDefaults(suiteName: "edit-\(UUID().uuidString)")!
        let session = AppSession(client: stub.client(), language: LanguageSetting(defaults: defaults), defaults: defaults)
        try await session.deleteEvent(eventId: eventId)
        #expect(stub.requests(to: eventPath).count == 1)
    }

    @MainActor @Test func aServerRejectionKeepsItsMessage() async {
        let stub = Stub(routes: [eventPath: .problem(status: 422, errors: ["segments": ["segments[0] must fall between the baby's birth date and today."]])])
        let defaults = UserDefaults(suiteName: "edit-\(UUID().uuidString)")!
        let session = AppSession(client: stub.client(), language: LanguageSetting(defaults: defaults), defaults: defaults)
        await #expect(throws: FlowError.rejected("segments[0] must fall between the baby's birth date and today.")) {
            _ = try await session.editEvent(eventId: eventId, EventEdit(notes: ""))
        }
    }
}
