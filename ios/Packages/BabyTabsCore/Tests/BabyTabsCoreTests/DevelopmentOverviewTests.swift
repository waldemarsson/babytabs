import Foundation
import Testing

@testable import BabyTabsCore

// The Development screen's sections (PWA `routes/development/+page.svelte`) and the Today card's
// rules (`DevelopmentCard.svelte`, `routes/+page.svelte`).

private let origin = "2026-01-01"

private func day(_ days: Int) -> String {
    LeapSchedule.addDays(origin, days) ?? ""
}

private func overview(_ days: Int, marks: [Int: LeapMark] = [:]) -> DevelopmentOverview {
    DevelopmentOverview(
        notes: DevelopmentNotes.buildStates(origin: origin, today: day(days)),
        leaps: LeapSchedule.buildStates(origin: origin, marks: marks, today: day(days))
    )
}

private func ids(_ rows: [DevelopmentRow]) -> [String] { rows.map(\.id) }

@Suite struct DevelopmentOverviewTests {
    @Test func leap1OngoingShowsTheWeekNoteAndLeap1Now() {
        let model = overview(30)
        #expect(model.current?.note.key == "week4")
        #expect(model.running.map(\.number) == [1])
        #expect(!model.allDone)
        #expect(ids(model.upcoming).prefix(3) == ["week5", "week6", "week7"])
        #expect(ids(model.past) == ["week3", "week2", "week1", "week0"])
    }

    @Test func comingUpMergesNotesAndLeapsByDateAscending() {
        let rows = overview(30).upcoming
        let dates = rows.map(\.on)
        #expect(dates == dates.sorted())
        // Leap 2 opens on day 56, the day week 8 does: both rows, note first like the PWA's stable sort.
        let i = ids(rows)
        #expect(i.firstIndex(of: "week8").map { $0 + 1 } == i.firstIndex(of: "leap2"))
    }

    @Test func earlierHoldsPastAndCompletedLeapsNewestFirst() {
        let model = overview(100, marks: [3: .completed])
        let dates = model.past.map(\.on)
        #expect(dates == dates.sorted(by: >))
        #expect(ids(model.past).contains("leap1"))
        #expect(ids(model.past).contains("leap3"))
        #expect(model.running.isEmpty)
    }

    @Test func aBabyBornBeforeItsDueDateHasNoNowUnlessALeapIsMarked() {
        let early = overview(-10)
        #expect(early.current == nil)
        #expect(early.running.isEmpty)
        #expect(early.past.isEmpty)
        #expect(early.upcoming.count == 62)
        #expect(!early.allDone)

        let marked = overview(-10, marks: [1: .inProgress])
        #expect(marked.running.map(\.number) == [1])
    }

    @Test func pastTheLastNoteIsAllDoneOnceLeap10IsClosed() {
        #expect(overview(761, marks: [10: .completed]).allDone)
    }

    @Test func aRunningLeap10SuppressesAllDone() {
        let model = overview(761)
        #expect(model.current == nil)
        #expect(model.running.map(\.number) == [10])
        #expect(!model.allDone)
    }

    @Test func comingUpShowsTheFourNearestUntilAllAreAskedFor() {
        // Day 71 is week 10; leap 3 opens with week 11.
        #expect(ids(overview(71).comingUp(showsAll: false)) == ["week11", "leap3", "week12", "week13"])
        // No leap opens in the four weeks after week 12.
        #expect(ids(overview(85).comingUp(showsAll: false)) == ["week13", "week14", "week15", "week16"])
        #expect(overview(71).comingUp(showsAll: true) == overview(71).upcoming)
    }

    @Test func comingUpWithFourOrFewerLeftShowsThemAll() {
        // Month 20 starts on day 609 and is followed by four, month 21 by three.
        let four = overview(609)
        #expect(ids(four.comingUp(showsAll: false)) == ["month21", "month22", "month23", "month24"])
        #expect(four.comingUp(showsAll: false) == four.upcoming)
        #expect(ids(overview(640).comingUp(showsAll: false)) == ["month22", "month23", "month24"])
    }

    @Test func aLeapStartsInTheNoteOfItsWeekOrMonth() {
        #expect(
            (1...10).map { DevelopmentNotes.atStart(ofLeap: $0)?.key } == [
                "week4", "week8", "week11", "week18", "week26", "week36", "week46", "month12", "month14", "month17",
            ])
        #expect(DevelopmentNotes.atStart(ofLeap: 11) == nil)
    }

    @Test func nothingBuiltIsNotAllDone() {
        #expect(!DevelopmentOverview(notes: [], leaps: []).allDone)
    }
}

@Suite struct DevelopmentCardContentTests {
    private func card(_ days: Int, marks: [Int: LeapMark] = [:], dueDate: String? = nil, track: Bool = true)
        -> DevelopmentCardContent?
    {
        DevelopmentCardContent(
            birthDate: origin, dueDate: dueDate, marks: marks, today: day(days), trackDevelopment: track)
    }

    @Test func showsTheWeekNoteAndTheOngoingLeap() {
        #expect(card(30)?.note.map(\.note.key) == "week4")
        #expect(card(30)?.leap?.number == 1)
    }

    @Test func aNoteAloneWhenNoLeapQualifies() {
        #expect(card(100)?.note.map(\.note.key) == "week14")
        #expect(card(100)?.leap == nil)
    }

    @Test func nothingWhenTrackingIsOff() {
        #expect(card(30, track: false) == nil)
    }

    @Test func nothingWhenThereIsNeitherANoteNorALeap() {
        #expect(card(800, marks: [10: .completed]) == nil)
    }

    @Test func countsFromTheDueDate() {
        // Due four weeks after birth: day 30 from birth is day 2 from the due date.
        #expect(card(30, dueDate: day(28))?.note.map(\.note.key) == "week0")
        #expect(card(30, dueDate: day(28))?.leap?.number == nil)
    }

    @Test func theLowerLeapWinsWhileTwoQualify() {
        #expect(card(64)?.leap?.number == 2)
    }
}

/// SWF-71 AC6: the Sleep plan's leap note.
@Suite struct SleepPlanLeapNoteTests {
    private func note(_ days: Int, marks: [Int: LeapMark] = [:], tracking: Bool = true) -> SleepPlanLeapNote? {
        SleepPlanLeapNote(
            DevelopmentCardContent(
                birthDate: origin, dueDate: nil, marks: marks, today: day(days), trackDevelopment: tracking))
    }

    @Test func anOngoingLeapIsUnderWay() { #expect(note(130) == .underWay(leap: 4)) }
    @Test func aLeapWithinTwoWeeksStartsInDays() { #expect(note(170) == .startsIn(leap: 5, days: 12)) }
    @Test func aLeapFurtherOutHasNoNote() { #expect(note(160) == nil) }
    @Test func aPastLeapHasNoNote() { #expect(note(155) == nil) }
    @Test func aLeapMarkedCompletedHasNoNote() { #expect(note(130, marks: [4: .completed]) == nil) }
    @Test func aLeapMarkedInProgressIsUnderWay() { #expect(note(155, marks: [4: .inProgress]) == .underWay(leap: 4)) }
    @Test func trackingOffHasNoNote() { #expect(note(130, tracking: false) == nil) }
    @Test func aDueDateCountsFromIt() {
        let card = DevelopmentCardContent(
            birthDate: day(-14), dueDate: origin, marks: [:], today: day(130), trackDevelopment: true)
        #expect(SleepPlanLeapNote(card) == .underWay(leap: 4))
    }
}
