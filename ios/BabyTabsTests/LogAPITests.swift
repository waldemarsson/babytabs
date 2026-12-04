import Foundation
import Testing
@testable import BabyTabs

private let babyId = UUID(uuidString: "5C3D0F7E-2A4B-4C1D-8E9F-0A1B2C3D4E5F")!
private let babyPath = "/api/v1/babies/5c3d0f7e-2a4b-4c1d-8e9f-0a1b2c3d4e5f"
private let eventId = "44444444-4444-4444-4444-444444444444"

private func eventJSON(_ detail: String, end: String? = "\"2026-07-30T13:30:00+00:00\"") -> String {
    #"{"id":"\#(eventId)","type":"x","startTime":"2026-07-30T12:05:00+00:00","endTime":\#(end ?? "null"),"notes":null,"detail":\#(detail),"loggedByName":"Ada"}"#
}

private let sleepJSON = eventJSON(#"{"kind":"sleep","durationMinutes":85,"isActive":false}"#)

private func body(_ request: URLRequest?) -> [String: Any]? {
    (try? JSONSerialization.jsonObject(with: request?.httpBody ?? Data())) as? [String: Any]
}

@Suite(.timeLimit(.minutes(1)))
struct LogAPITests {
    // MARK: Request shapes

    @Test func startSleepPostsToTheBabyWithNoBody() async throws {
        let stub = Stub(routes: ["\(babyPath)/sleep/start": .json(eventJSON(#"{"kind":"sleep","durationMinutes":0,"isActive":true}"#, end: nil))])
        let event = try await stub.client().startSleep(babyId: babyId)
        let request = try #require(stub.requests(to: "\(babyPath)/sleep/start").first)
        #expect(request.httpMethod == "POST")
        #expect(request.httpBody == nil)
        #expect(event.id == eventId && event.endTime == nil)
    }

    @Test func stopSleepPostsToTheEvent() async throws {
        let stub = Stub(routes: ["/api/v1/events/\(eventId)/sleep/stop": .json(sleepJSON)])
        let event = try await stub.client().stopSleep(eventId: eventId)
        #expect(stub.requests(to: "/api/v1/events/\(eventId)/sleep/stop").first?.httpMethod == "POST")
        #expect(event.detail == .sleep(durationMinutes: 85, isActive: false))
    }

    @Test func editSleepStartPatchesOnlyTheStartTime() async throws {
        let stub = Stub(routes: ["/api/v1/events/\(eventId)": .json(sleepJSON)])
        _ = try await stub.client().editSleepStart(eventId: eventId, startTime: APIDate.parse("2026-07-30T12:05:00Z")!)
        let request = try #require(stub.requests(to: "/api/v1/events/\(eventId)").first)
        #expect(request.httpMethod == "PATCH")
        let sent = try #require(body(request))
        #expect(Set(sent.keys) == ["startTime"])
        #expect((sent["startTime"] as? String).flatMap(APIDate.parse) == APIDate.parse("2026-07-30T12:05:00Z"))
    }

    @Test func logBottleSendsTheAmountAndNoTime() async throws {
        let stub = Stub(routes: ["\(babyPath)/feeds/bottle": .json(eventJSON(#"{"kind":"bottle","amountMl":90}"#))])
        _ = try await stub.client().logBottle(babyId: babyId, amountMl: 90)
        let sent = try #require(body(stub.requests(to: "\(babyPath)/feeds/bottle").first))
        #expect(sent["amountMl"] as? Int == 90)
        #expect(sent["fedAt"] == nil)
        #expect(sent["notes"] == nil || sent["notes"] is NSNull)
    }

    @Test func logDiaperSendsTheOptionAndNote() async throws {
        let stub = Stub(routes: ["\(babyPath)/diapers": .json(eventJSON(#"{"kind":"diaper","diaperType":"poop","size":"large"}"#))])
        _ = try await stub.client().logDiaper(babyId: babyId, DiaperOption(type: .poop, size: .large), notes: "test note")
        let sent = try #require(body(stub.requests(to: "\(babyPath)/diapers").first))
        #expect(sent["pee"] as? Bool == false)
        #expect(sent["poop"] as? Bool == true)
        #expect(sent["size"] as? String == "large")
        #expect(sent["notes"] as? String == "test note")
        #expect(sent["changedAt"] == nil)
    }

    @Test func logVitaminDPostsNoBody() async throws {
        let stub = Stub(routes: ["\(babyPath)/vitamin-d": .json(eventJSON(#"{"kind":"vitaminD","drops":5}"#))])
        _ = try await stub.client().logVitaminD(babyId: babyId)
        let request = try #require(stub.requests(to: "\(babyPath)/vitamin-d").first)
        #expect(request.httpMethod == "POST")
        #expect(request.httpBody == nil)
    }

    // MARK: Diaper options

    @Test func theSevenDiaperOptionsMapToPeePoopAndSize() {
        let requests = DiaperOption.all.map { DiaperRequest(option: $0, notes: nil) }
        #expect(requests.map { [$0.pee, $0.poop] } == [
            [true, false], [true, false], [false, true], [false, true], [true, true], [true, true], [false, false],
        ])
        #expect(requests.map(\.size) == [.small, .large, .small, .large, .small, .large, nil])
    }

    @Test func emptyDiaperSendsNoSize() throws {
        let data = try APIClient.jsonEncoder.encode(DiaperRequest(option: DiaperOption(type: .empty, size: nil), notes: nil))
        let sent = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(sent["size"] == nil || sent["size"] is NSNull)
        #expect(sent["pee"] as? Bool == false && sent["poop"] as? Bool == false)
    }

    // MARK: Error mapping (the spec's E1–E8)

    @Test func startSleepConflictIsAlreadyRunning() {
        #expect(FlowError.startSleep(APIError.http(status: 409, detail: "An active sleep session already exists for this baby.")) == .sleepAlreadyRunning)
    }

    @Test func stopSleepConflictAndNotFound() {
        #expect(FlowError.stopSleep(APIError.http(status: 409, detail: nil)) == .sleepAlreadyStopped)
        #expect(FlowError.stopSleep(APIError.http(status: 404, detail: nil)) == .sleepGone)
    }

    @Test func editStartValidationTellsFutureFromBirthDate() {
        let future = APIError.validation(fieldErrors: ["startTime": ["startTime must not be in the future."]], detail: nil)
        let beforeBirth = APIError.validation(fieldErrors: ["startTime": ["startTime must fall between the baby's birth date and today."]], detail: nil)
        #expect(FlowError.editSleepStart(future) == .startInFuture)
        #expect(FlowError.editSleepStart(beforeBirth) == .startBeforeBirth)
        #expect(FlowError.editSleepStart(APIError.http(status: 404, detail: nil)) == .sleepGone)
    }

    @Test func bottleAmountValidation() {
        let error = APIError.validation(fieldErrors: ["amountMl": ["amountMl must be greater than 0."]], detail: nil)
        #expect(FlowError.logBottle(error) == .amountTooSmall)
    }

    @Test func vitaminDConflictIsSilent() {
        let mapped = FlowError.logVitaminD(APIError.http(status: 409, detail: nil))
        #expect(mapped == .doseAlreadyLogged)
        #expect(mapped.message == nil)
    }

    @Test func diaperSizeValidationFallsBackToTheGeneralMessage() {
        let error = APIError.validation(fieldErrors: ["size": ["size is required."]], detail: nil)
        #expect(FlowError.general(error) == .failed(status: nil))
    }

    @Test func everyLogMapperKeepsTheGeneralCases() {
        let mappers: [(any Error) -> FlowError] = [FlowError.startSleep, FlowError.stopSleep, FlowError.editSleepStart, FlowError.logBottle, FlowError.logVitaminD]
        for map in mappers {
            #expect(map(APIError.unreachable(.notConnectedToInternet)) == .unreachable)
            #expect(map(APIError.server(status: 503)) == .failed(status: 503))
            #expect(map(APIError.signedOut) == .signedOut)
        }
    }

    @Test func newMessagesHaveCopy() {
        for error in [FlowError.sleepAlreadyRunning, .sleepAlreadyStopped, .sleepGone, .startInFuture, .startBeforeBirth, .amountTooSmall] {
            #expect(error.message != nil)
        }
    }
}
