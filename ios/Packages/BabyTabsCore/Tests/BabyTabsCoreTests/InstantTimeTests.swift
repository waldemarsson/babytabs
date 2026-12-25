import Foundation
import Testing

@testable import BabyTabsCore

/// SWF-172: a bottle or diaper's own time, in the edit draft, the picker's limits and the errors.
struct InstantTimeTests {
    private let at = APIDate.parse("2026-07-30T09:44:42Z")!

    private func bottle(_ amountMl: Int = 90) -> EventResponse {
        EventResponse(id: "1", startTime: at, endTime: at, detail: .bottle(amountMl: amountMl))
    }

    @Test func untouchedTimeKeepsItsSecondsAndSavesNothing() throws {
        var draft = try #require(EventDraft(bottle()))
        #expect(draft.time == at)
        #expect(!draft.canSave)
        // The picker hands back the minute it already showed: still no change.
        draft.time = EventDraft.minute(at)
        #expect(!draft.canSave)
        draft.note = "Warm"
        #expect(draft.edit == EventEdit(notes: "Warm"))
    }

    @Test func aChangedTimeAloneCanBeSaved() throws {
        let earlier = EventDraft.minute(at.addingTimeInterval(-3600))
        for detail in [EventResponse.Detail.bottle(amountMl: 90), .diaper(.pee, size: .small)] {
            var draft = try #require(EventDraft(EventResponse(id: "1", startTime: at, endTime: at, detail: detail)))
            draft.time = earlier
            #expect(draft.canSave)
            #expect(draft.edit == EventEdit(startTime: earlier))
        }
    }

    @Test func timeAndAmountAreOneEdit() throws {
        let earlier = EventDraft.minute(at.addingTimeInterval(-3600))
        var draft = try #require(EventDraft(bottle()))
        draft.time = earlier
        draft.fields = .bottle(preset: 120, customOpen: false, customText: "")
        #expect(draft.edit == EventEdit(startTime: earlier, amountMl: 120))
    }

    @Test func pickerStopsAtTheBirthDateAndNow() throws {
        let birth = try AppTimeZone.dayRange("2026-06-01").start
        #expect(InstantRules.pickable(birthDate: "2026-06-01", now: at) == birth...at)
        // An imported event from before the birth date still shows its own time.
        let imported = birth.addingTimeInterval(-86_400)
        #expect(InstantRules.pickable(birthDate: "2026-06-01", now: at, including: imported) == imported...at)
        // A birth date that starts after now (a zone switch) must not crash the range.
        #expect(InstantRules.pickable(birthDate: "2026-07-31", now: at).lowerBound == at)
    }

    @Test func timeErrorsHaveTheirOwnCopy() {
        let future = LocalStoreError.validation(field: "time", message: "time must not be in the future.")
        let before = LocalStoreError.validation(field: "time", message: "time must not be before the birth date.")
        for map in [FlowError.logBottle, FlowError.general, FlowError.editEvent] {
            #expect(map(future) == .timeInFuture)
            #expect(map(before) == .timeBeforeBirth)
        }
        // Edit sleep keeps its own.
        #expect(
            FlowError.editEvent(
                LocalStoreError.validation(field: "startTime", message: "startTime must not be in the future."))
                == .startInFuture)
        #expect(
            FlowError.editEvent(
                LocalStoreError.validation(
                    field: "endTime", message: "endTime must be greater than or equal to startTime."))
                == .endBeforeStart
        )
    }
}
