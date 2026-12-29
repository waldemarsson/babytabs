import Foundation
import Testing

@testable import BabyTabsCore

/// SWF-220: solids in the stored payload, the edit draft and Today's model.
struct SolidsTests {
    private let at = APIDate.parse("2026-07-30T09:44:42Z")!

    private func solids(_ size: SolidsSize?, notes: String? = nil) -> EventResponse {
        EventResponse(id: "1", startTime: at, endTime: at, detail: .solids(size: size), notes: notes)
    }

    /// Synced for good, so the exact words matter.
    @Test func theStoredFormatIsFixed() {
        #expect(LocalEventType.solids.rawValue == "solids")
        #expect(
            SolidsSize.allCases.map { LocalEventJSON.encode(SolidsPayload(size: $0)) }
                == [#"{"size":"taste"}"#, #"{"size":"small"}"#, #"{"size":"large"}"#])
    }

    @Test(arguments: ["{}", #"{"size":"huge"}"#, #"{"size":3}"#, "", "garbage"])
    func aMissingOrUnknownSizeIsNoSize(json: String) {
        #expect(SolidsPayload.size(fromJSON: json) == nil)
    }

    @Test func eachFieldIsEditedOnItsOwn() throws {
        var draft = try #require(EventDraft(solids(.small, notes: "Banana")))
        #expect(draft.fields == .solids(.small) && !draft.canSave)
        draft.fields = .solids(.large)
        #expect(draft.edit == EventEdit(solidsSize: .large))
        draft.fields = .solids(.small)
        let earlier = EventDraft.minute(at.addingTimeInterval(-3600))
        draft.time = earlier
        #expect(draft.edit == EventEdit(startTime: earlier))
        draft.note = ""
        #expect(draft.edit == EventEdit(startTime: earlier, notes: ""))
    }

    @Test func editingAnUnknownSizesNoteOrTimeWritesNoSize() throws {
        var draft = try #require(EventDraft(solids(nil)))
        draft.note = "Avocado"
        #expect(draft.edit == EventEdit(notes: "Avocado"))
        #expect(draft.edit?.patch.solidsSize == nil)
    }

    /// AC9, D3.
    @Test func theFeedSheetShowsOnlyTheTypesThatAreOn() {
        let all = Set(FeedType.allCases)
        #expect(FeedTypeRules.groups(shown: all, breastfeedRuns: false) == [.breast, .bottle, .solids])
        #expect(FeedTypeRules.groups(shown: [.breast, .solids], breastfeedRuns: false) == [.breast, .solids])
        #expect(FeedTypeRules.groups(shown: all, breastfeedRuns: true) == [.bottle])
        #expect(FeedTypeRules.groups(shown: [.breast, .solids], breastfeedRuns: true) == [])
        #expect(!FeedTypeRules.showsTimeAndNote([.breast]))
        #expect(FeedTypeRules.showsTimeAndNote([.solids]) && FeedTypeRules.showsTimeAndNote([.breast, .bottle]))
    }

    @Test func onlyTheLastTypeCannotBeTurnedOff() {
        for type in FeedType.allCases {
            #expect(!FeedTypeRules.canTurnOff(type, shown: [type]))
            #expect(FeedTypeRules.canTurnOff(type, shown: Set(FeedType.allCases)))
        }
    }

    @Test func solidsCountAsFeedsAndBecomeTheLastFeed() throws {
        let day = try BabyDay("2026-07-30")
        let events = [
            solids(.large, notes: "Porridge"), solids(nil),
            EventResponse(id: "2", startTime: at, endTime: at, detail: .bottle(amountMl: 90)),
        ]
        let model = TodayRules.buildTodayViewModel(
            today: TodayResponse(lastFeed: .solids(at: at, size: .large), diaperCounts: .zero), events: events,
            fetchedAt: at, day: day)
        #expect(model.lastFeed == LastFeed(detail: .solids(size: .large), at: at))
        #expect(model.events[0].detail.kind == .solids && model.events[0].notes == "Porridge")
        let totals = TodayRules.buildDailyTotals(model.events, day: day, now: at)
        #expect(totals.feedCount == 3 && totals.solidsCount == 2 && totals.bottleMl == 90)
    }
}
