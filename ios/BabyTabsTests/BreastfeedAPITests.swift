import Foundation
import Testing
@testable import BabyTabs

private let babyId = UUID(uuidString: "5C3D0F7E-2A4B-4C1D-8E9F-0A1B2C3D4E5F")!
private let babyPath = "/api/v1/babies/5c3d0f7e-2a4b-4c1d-8e9f-0a1b2c3d4e5f"
private let eventId = "66666666-6666-6666-6666-666666666666"

private let runningJSON = #"{"eventId":"\#(eventId)","isActive":true,"leftMinutes":3,"rightMinutes":0,"currentSide":"right","currentSideStartedAt":"2026-07-30T12:08:00+00:00","isPaused":false}"#
private let pausedJSON = #"{"eventId":"\#(eventId)","isActive":true,"leftMinutes":3,"rightMinutes":2,"currentSide":"right","currentSideStartedAt":null,"isPaused":true}"#
private let finishedJSON = #"{"id":"\#(eventId)","type":"breast","startTime":"2026-07-30T12:05:00+00:00","endTime":"2026-07-30T12:15:00+00:00","notes":null,"detail":{"kind":"breastfeed","durationMinutes":10,"leftMinutes":6,"rightMinutes":4,"isActive":false,"segments":[]},"loggedByName":"Ada"}"#

private func body(_ request: URLRequest?) -> [String: Any]? {
    (try? JSONSerialization.jsonObject(with: request?.httpBody ?? Data())) as? [String: Any]
}

@Suite(.timeLimit(.minutes(1)))
struct BreastfeedAPITests {
    // MARK: Request shapes

    @Test func recommendationGetsTheBabysSide() async throws {
        let path = "\(babyPath)/feeds/breast/recommendation"
        let stub = Stub(routes: [path: .json(#"{"side":"right"}"#)])
        let side = try await stub.client().breastRecommendation(babyId: babyId)
        #expect(side == .right)
        #expect(stub.requests(to: path).first?.httpMethod == "GET")
    }

    @Test func aNullRecommendationIsNil() async throws {
        let stub = Stub(routes: ["\(babyPath)/feeds/breast/recommendation": .json(#"{"side":null}"#)])
        #expect(try await stub.client().breastRecommendation(babyId: babyId) == nil)
    }

    @Test func startPostsTheSideWithTheCSRFHeader() async throws {
        let path = "\(babyPath)/feeds/breast/start"
        let stub = Stub(routes: [path: .json(runningJSON)])
        _ = try await stub.client().startBreastfeed(babyId: babyId, side: .left)
        let request = try #require(stub.requests(to: path).first)
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "X-CSRF-TOKEN") == "csrf-1")
        let sent = try #require(body(request))
        #expect(sent.count == 1 && sent["side"] as? String == "left")
    }

    @Test(arguments: [BreastfeedAction.switch, .pause, .resume])
    func sessionActionsPostAnEmptyObjectToTheEvent(_ action: BreastfeedAction) async throws {
        let path = "/api/v1/events/\(eventId)/feeds/breast/\(action.rawValue)"
        let stub = Stub(routes: [path: .json(runningJSON)])
        _ = try await stub.client().breastfeedAction(action, eventId: eventId)
        let request = try #require(stub.requests(to: path).first)
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "X-CSRF-TOKEN") == "csrf-1")
        #expect(try #require(body(request)).isEmpty)
    }

    @Test func finishPostsAnEmptyObjectAndDecodesTheEvent() async throws {
        let path = "/api/v1/events/\(eventId)/feeds/breast/finish"
        let stub = Stub(routes: [path: .json(finishedJSON)])
        let event = try await stub.client().finishBreastfeed(eventId: eventId)
        let request = try #require(stub.requests(to: path).first)
        #expect(request.httpMethod == "POST")
        #expect(try #require(body(request)).isEmpty)
        #expect(event.detail == .breastfeed(durationMinutes: 10, leftMinutes: 6, rightMinutes: 4, isActive: false))
    }

    // MARK: Decoding

    @Test func decodesARunningSession() async throws {
        let stub = Stub(routes: ["/api/v1/events/\(eventId)/feeds/breast/switch": .json(runningJSON)])
        let session = try await stub.client().breastfeedAction(.switch, eventId: eventId)
        #expect(session == BreastSession(eventId: eventId, isActive: true, leftMinutes: 3, rightMinutes: 0, currentSide: .right, currentSideStartedAt: APIDate.parse("2026-07-30T12:08:00Z"), isPaused: false))
    }

    @Test func decodesAPausedSessionWithNoOpenSegment() async throws {
        let stub = Stub(routes: ["/api/v1/events/\(eventId)/feeds/breast/pause": .json(pausedJSON)])
        let session = try await stub.client().breastfeedAction(.pause, eventId: eventId)
        #expect(session.isPaused)
        #expect(session.currentSideStartedAt == nil)
        #expect(session.currentSide == .right)
        #expect(session.leftMinutes == 3 && session.rightMinutes == 2)
    }

    @Test func todaysBreastfeedCarriesItsEventId() throws {
        let json = #"{"lastSleep":null,"lastFeed":{"kind":"breastfeed","eventId":"\#(eventId)","at":"2026-07-30T12:05:00+00:00","isActive":true,"leftMinutes":0,"rightMinutes":0,"currentSide":"left","currentSideStartedAt":"2026-07-30T12:05:00+00:00","isPaused":false},"lastDiaper":null,"diaperCounts":{"total":0,"pee":0,"poop":0,"empty":0},"vitaminD":null}"#
        let today = try APIClient.jsonDecoder.decode(TodayResponse.self, from: Data(json.utf8))
        let model = TodayRules.buildTodayViewModel(today: today, events: [], fetchedAt: .now, date: "2026-07-30")
        #expect(model.activeBreastfeed?.eventId == eventId)
    }

    // MARK: Error mapping

    @Test func startConflictOpensTheRunningSessionQuietly() {
        let mapped = FlowError.startBreastfeed(APIError.http(status: 409, detail: "An active breastfeed already exists."))
        #expect(mapped == .breastfeedAlreadyRunning)
        #expect(mapped.message == nil)
    }

    @Test func actionConflictSaysItChangedElsewhere() {
        #expect(FlowError.breastfeedAction(APIError.http(status: 409, detail: nil)) == .breastfeedChanged)
        #expect(FlowError.breastfeedChanged.message != nil)
        #expect(FlowError.breastfeedAction(APIError.http(status: 404, detail: nil)) == .breastfeedGone)
    }

    @Test func finishConflictOrNotFoundIsGone() {
        #expect(FlowError.finishBreastfeed(APIError.http(status: 409, detail: nil)) == .breastfeedGone)
        #expect(FlowError.finishBreastfeed(APIError.http(status: 404, detail: nil)) == .breastfeedGone)
        #expect(FlowError.breastfeedGone.message == nil)
    }

    @Test func everyBreastfeedMapperKeepsTheGeneralCases() {
        let mappers: [(any Error) -> FlowError] = [FlowError.startBreastfeed, FlowError.breastfeedAction, FlowError.finishBreastfeed]
        for map in mappers {
            #expect(map(APIError.unreachable(.notConnectedToInternet)) == .unreachable)
            #expect(map(APIError.server(status: 503)) == .failed(status: 503))
            #expect(map(APIError.signedOut) == .signedOut)
        }
    }
}
