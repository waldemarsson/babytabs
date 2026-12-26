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

/// SWF-189: a dismissed line stays hidden while its note is current, unless a leap gets under way.
@Suite struct DevelopmentDismissalTests {
    private func card(_ days: Int, marks: [Int: LeapMark] = [:]) throws -> DevelopmentCardContent {
        try #require(
            DevelopmentCardContent(
                birthDate: origin, dueDate: nil, marks: marks, today: day(days), trackDevelopment: true))
    }

    private func dismissed(_ days: Int, marks: [Int: LeapMark] = [:]) throws -> DevelopmentDismissal {
        DevelopmentDismissal(try card(days, marks: marks), after: nil)
    }

    @Test(arguments: [
        // Week 14, week 28 (two weeks) and month 12 to the next note.
        (98, 104, 105), (196, 209, 210), (365, 384, 396),
    ])
    func hiddenUntilTheNextNote(from: Int, last: Int, next: Int) throws {
        let dismissal = try dismissed(from)
        #expect(dismissal.hides(try card(from)))
        #expect(dismissal.hides(try card(last)))
        #expect(!dismissal.hides(try card(next)))
    }

    @Test(arguments: [(8, 385), (9, 448), (10, 525)])
    func aLeapStartingDuringTheNoteBringsItBackOnce(leap: Int, start: Int) throws {
        let before = try card(start - 1)
        let after = try card(start)
        #expect(before.note == after.note, "leap \(leap) starts with a note")
        let dismissal = try dismissed(start - 1)
        #expect(!dismissal.hides(after))
        let again = DevelopmentDismissal(after, after: dismissal)
        #expect(again.hides(after))
        #expect(again.hides(try card(start + 1)))
    }

    @Test func aLeapMarkedAsStartedBringsItBackOnce() throws {
        let marked = try card(100, marks: [4: .inProgress])
        let dismissal = try dismissed(100)
        #expect(!dismissal.hides(marked))
        let again = DevelopmentDismissal(marked, after: dismissal)
        #expect(again.hides(marked))
        // Cleared, dismissed for another leap, and marked again: each leap returns only once.
        let third = DevelopmentDismissal(try card(100, marks: [5: .inProgress]), after: again)
        #expect(third.hides(marked))
    }

    @Test func aLeapComingUpDoesNot() throws {
        #expect(try card(366).leap == nil)
        // Leap 8 (day 385) comes within two weeks on day 371, inside month 12.
        let soon = try card(371)
        #expect(soon.leap?.number == 8)
        #expect(soon.note?.note.key == "month12")
        #expect(try dismissed(366).hides(soon))
    }

    @Test func aLeapThatEndsOrIsMarkedDoneDoesNot() throws {
        // Leap 2 ends after day 65, inside week 9.
        #expect(try card(65).runningLeaps == [2])
        #expect(try dismissed(65).hides(try card(66)))
        #expect(try dismissed(64).hides(try card(64, marks: [2: .completed])))
        // With two under way, the one left was already there.
        let both = try card(64, marks: [3: .inProgress])
        #expect(both.leap?.number == 2)
        #expect(DevelopmentDismissal(both, after: nil).hides(try card(66, marks: [3: .inProgress])))
        // The mark's own leap was already under way by date.
        #expect(try dismissed(64).hides(try card(64, marks: [2: .inProgress])))
    }

    @Test func aLeapWithoutANoteStaysHidden() throws {
        let last = try card(800)
        #expect(last.note == nil)
        #expect(last.leap?.number == 10)
        let dismissal = try dismissed(800)
        #expect(dismissal.hides(try card(900)))
        #expect(!(try dismissed(740).hides(last)))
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
