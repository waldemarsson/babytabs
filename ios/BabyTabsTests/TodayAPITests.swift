import Foundation
import Testing
@testable import BabyTabs

private let babyId = UUID(uuidString: "5C3D0F7E-2A4B-4C1D-8E9F-0A1B2C3D4E5F")!

private let todayJSON = #"""
{"lastSleep":{"eventId":"11111111-1111-1111-1111-111111111111","isActive":false,"startedAt":"2026-07-30T13:00:00+00:00","endedAt":"2026-07-30T14:30:00.5+00:00","durationMinutes":90},
 "lastFeed":{"kind":"breastfeed","eventId":"22222222-2222-2222-2222-222222222222","at":"2026-07-30T12:05:00+00:00","isActive":true,"leftMinutes":10,"rightMinutes":0,"currentSide":"left","currentSideStartedAt":"2026-07-30T12:05:00+00:00","isPaused":false},
 "lastDiaper":{"diaperType":"empty","size":null,"at":"2026-07-30T11:00:00+00:00"},
 "suggestedNextBreastSide":"right",
 "diaperCounts":{"total":3,"pee":2,"poop":2,"empty":1},
 "vitaminD":{"eventId":"33333333-3333-3333-3333-333333333333","at":"2026-07-30T08:00:00+00:00","loggedByName":"Ada"}}
"""#

private let emptyTodayJSON = #"{"lastSleep":null,"lastFeed":null,"lastDiaper":null,"suggestedNextBreastSide":null,"diaperCounts":{"total":0,"pee":0,"poop":0,"empty":0},"vitaminD":null}"#

private func event(_ detail: String, type: String, end: String? = "\"2026-07-30T12:05:00+00:00\"", dayMinutes: String = "null", by: String = "\"Ada\"") -> String {
    #"{"id":"44444444-4444-4444-4444-444444444444","type":"\#(type)","startTime":"2026-07-30T12:05:00+00:00","endTime":\#(end ?? "null"),"notes":null,"detail":\#(detail),"loggedByName":\#(by),"dayMinutes":\#(dayMinutes)}"#
}

private let eventsJSON = "[" + [
    event(#"{"kind":"sleep","durationMinutes":60,"isActive":true}"#, type: "sleep", end: nil, dayMinutes: "60"),
    event(#"{"kind":"bottle","amountMl":90}"#, type: "bottle"),
    event(#"{"kind":"breastfeed","durationMinutes":18,"leftMinutes":10,"rightMinutes":8,"isActive":false,"segments":[{"side":"left","startedAt":"2026-07-30T12:05:00+00:00","endedAt":"2026-07-30T12:15:00+00:00"}]}"#, type: "breast", dayMinutes: "18"),
    event(#"{"kind":"diaper","diaperType":"both","size":"large"}"#, type: "diaper", by: "null"),
    event(#"{"kind":"diaper","diaperType":"empty","size":null}"#, type: "diaper"),
    event(#"{"kind":"vitaminD","drops":5}"#, type: "vitaminD"),
].joined(separator: ",") + "]"

@Suite(.timeLimit(.minutes(1)))
struct TodayAPITests {
    private let todayPath = "/api/v1/babies/5c3d0f7e-2a4b-4c1d-8e9f-0a1b2c3d4e5f/today"
    private let eventsPath = "/api/v1/babies/5c3d0f7e-2a4b-4c1d-8e9f-0a1b2c3d4e5f/events"

    @Test func todayDecodesEverySummaryKind() async throws {
        let stub = Stub(routes: [todayPath: .json(todayJSON)])
        let today = try await stub.client().today(babyId: babyId, date: "2026-07-30")
        #expect(today.lastSleep?.durationMinutes == 90)
        #expect(today.lastSleep?.endedAt == APIDate.parse("2026-07-30T14:30:00.5Z"))
        guard case .breastfeed(let feed) = today.lastFeed else { Issue.record("not a breastfeed"); return }
        #expect(feed.isActive && feed.currentSide == .left && !feed.isPaused && feed.leftMinutes == 10)
        #expect(today.lastDiaper == DiaperSummary(diaperType: .empty, size: nil, at: APIDate.parse("2026-07-30T11:00:00Z")!))
        #expect(today.diaperCounts == DiaperCounts(total: 3, pee: 2, poop: 2, empty: 1))
        #expect(today.vitaminD?.loggedByName == "Ada")
    }

    @Test func todayDecodesABottleAndAllNulls() async throws {
        let bottle = emptyTodayJSON.replacingOccurrences(of: #""lastFeed":null"#, with: #""lastFeed":{"kind":"bottle","at":"2026-07-30T12:05:00+00:00","amountMl":90}"#)
        let stub = Stub(routes: [todayPath: .json(bottle)])
        let today = try await stub.client().today(babyId: babyId, date: "2026-07-30")
        #expect(today.lastFeed == .bottle(at: APIDate.parse("2026-07-30T12:05:00Z")!, amountMl: 90))
        #expect(today.lastSleep == nil && today.lastDiaper == nil && today.vitaminD == nil)
    }

    @Test func eventsDecodeEveryDetailKind() async throws {
        let stub = Stub(routes: [eventsPath: .json(eventsJSON)])
        let events = try await stub.client().events(babyId: babyId, date: "2026-07-30")
        #expect(events.map(\.detail) == [
            .sleep(durationMinutes: 60, isActive: true),
            .bottle(amountMl: 90),
            .breastfeed(durationMinutes: 18, leftMinutes: 10, rightMinutes: 8, isActive: false),
            .diaper(.both, size: .large),
            .diaper(.empty, size: nil),
            .vitaminD(drops: 5),
        ])
        #expect(events[0].endTime == nil && events[0].dayMinutes == 60)
        #expect(events[1].dayMinutes == nil && events[1].loggedByName == "Ada")
        #expect(events[3].loggedByName == nil)
    }

    @Test func anUnknownEventKindIsADecodingError() async throws {
        let stub = Stub(routes: [eventsPath: .json("[" + event(#"{"kind":"weight","grams":4000}"#, type: "weight") + "]")])
        await #expect(throws: APIError.decoding) { try await stub.client().events(babyId: babyId, date: "2026-07-30") }
    }

    // AC2
    @Test(arguments: ["2026-07-30", "2026-07-29"])
    func todayAndEventsAskForTheSameDate(date: String) async throws {
        let stub = Stub(routes: [todayPath: .json(emptyTodayJSON), eventsPath: .json("[]")])
        let client = stub.client()
        _ = try await client.today(babyId: babyId, date: date)
        _ = try await client.events(babyId: babyId, date: date)
        let urls = stub.requests.map { $0.url!.absoluteString }
        #expect(urls == [
            "http://stub.test\(todayPath)?date=\(date)",
            "http://stub.test\(eventsPath)?date=\(date)",
        ])
    }
}

@Suite(.timeLimit(.minutes(1)))
struct HouseholdPreferencesDecodingTests {
    private static let base = #"{"id":"0b5b6c0e-9f1a-4e55-8b11-2f0b1f6e7a21","inviteCode":"ABCD-EFGH","members":[],"babies":[]"#

    private func decode(_ tail: String) throws -> Household {
        try APIClient.jsonDecoder.decode(Household.self, from: Data((Self.base + tail + "}").utf8))
    }

    @Test func decodesPreferences() throws {
        let household = try decode(#","preferences":{"trackSleep":true,"trackFeed":false,"trackDiaper":true,"trackVitaminD":true,"trackDevelopment":false,"vitaminDWarningEnabled":true,"vitaminDWarningHour":12}"#)
        #expect(household.preferences == HouseholdPreferences(trackSleep: true, trackFeed: false, trackDiaper: true, trackVitaminD: true, trackDevelopment: false, vitaminDWarningEnabled: true, vitaminDWarningHour: 12))
    }

    @Test func missingPreferencesAreNotYetKnown() throws {
        #expect(try decode("").preferences == nil)
    }

    @Test func undecodablePreferencesAreNotYetKnownRatherThanAFailure() throws {
        #expect(try decode(#","preferences":{"trackSleep":"yes"}"#).preferences == nil)
    }
}
