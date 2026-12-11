import Foundation
import Testing

@testable import BabyTabs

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

@Suite struct DevelopmentFormatTests {
    let en = DevelopmentFormat(language: "en")
    let sv = DevelopmentFormat(language: "sv")

    @Test func leapTimingCoversEveryCase() {
        #expect(en.leapTiming(daysUntilStart: 5) == "Starts in 5 days")
        #expect(en.leapTiming(daysUntilStart: 1) == "Starts tomorrow")
        #expect(en.leapTiming(daysUntilStart: 0) == "Starts today")
        #expect(en.leapTiming(daysUntilStart: -1) == "Started yesterday")
        #expect(en.leapTiming(daysUntilStart: -4) == "Started 4 days ago")
        #expect(sv.leapTiming(daysUntilStart: 5) == "Börjar om 5 dagar")
        #expect(sv.leapTiming(daysUntilStart: -4) == "Började för 4 dagar sedan")
    }

    @Test func labelsComeFromTheEntry() {
        let week = DevelopmentNotes.all[9]
        let month = DevelopmentNotes.all[41]
        #expect(en.noteLabel(week) == "Week 9")
        #expect(sv.noteLabel(month) == "Månad 14")
        #expect(en.noteName(week) == "Colour arrives")
        #expect(en.leapNumbered(3) == "Leap 3")
        #expect(sv.leapName(1) == "Upplevelser i fokus")
    }

    @Test func rangesUseTheBirthDateFormat() {
        let open = LeapState(number: 9, status: .upcoming, startsOn: "2027-03-25", endsOn: nil, daysUntilStart: 1)
        let bounded = LeapState(
            number: 1, status: .ongoing, startsOn: "2026-07-29", endsOn: "2026-08-02", daysUntilStart: 0)
        #expect(en.range(open) == "From Mar 25, 2027")
        #expect(en.range(bounded) == "Jul 29, 2026 – Aug 2, 2026")
    }

    @Test func actionsCycleWithTheStatus() {
        #expect(en.action(for: .upcoming) == "Mark as started")
        #expect(en.action(for: .ongoing) == "Mark as started")
        #expect(en.action(for: .inProgress) == "Mark as done")
        #expect(en.action(for: .completed) == "Clear")
        #expect(DevelopmentStore.nextMark(after: .ongoing) == .inProgress)
        #expect(DevelopmentStore.nextMark(after: .inProgress) == .completed)
        #expect(DevelopmentStore.nextMark(after: .completed) == nil)
    }
}
