import Foundation
import Testing

@testable import BabyTabsCore

// AC1: a case-by-case port of `frontend/src/lib/leap-schedule.test.ts`.

private let origin = "2026-01-01"

/// The Stockholm calendar date `days` after the origin — how these tests express a baby's age.
private func dayAfterOrigin(_ days: Int) -> String {
    LeapSchedule.addDays(origin, days) ?? ""
}

private func statusOn(_ day: Int, _ leapNumber: Int, marks: [Int: LeapMark] = [:]) -> LeapStatus? {
    LeapSchedule.buildStates(origin: origin, marks: marks, today: dayAfterOrigin(day))
        .first { $0.number == leapNumber }?.status
}

private func state(_ states: [LeapState], _ number: Int) -> LeapState? {
    states.first { $0.number == number }
}

@Suite struct LeapScheduleTests {
    @Suite("the catalogue") struct Catalogue {
        @Test("has ten leaps, numbered 1 to 10 in ascending order")
        func tenLeaps() {
            #expect(LeapSchedule.windows.map(\.number) == Array(1...10))
        }

        // A window that started before the previous one ended would make two leaps ongoing at once,
        // which the Today card has no way to show.
        @Test("never overlaps two bounded windows")
        func noOverlap() {
            for (previous, current) in zip(LeapSchedule.windows, LeapSchedule.windows.dropFirst()) {
                if let end = previous.endDay {
                    #expect(current.startDay > end)
                }
            }
        }

        @Test("leaves exactly the two leaps the source gives no duration for open-ended")
        func openEnded() {
            #expect(LeapSchedule.windows.filter { $0.endDay == nil }.map(\.number) == [9, 10])
        }
    }

    @Suite("leapOrigin") struct Origin {
        @Test("prefers the due date")
        func prefersDueDate() {
            #expect(LeapSchedule.origin(birthDate: "2026-06-14", dueDate: "2026-07-12") == "2026-07-12")
        }

        @Test("falls back to the birth date when no due date was given")
        func fallsBack() {
            #expect(LeapSchedule.origin(birthDate: "2026-06-14", dueDate: nil) == "2026-06-14")
        }

        @Test("shifts every window by the gap between the two dates")
        func shifts() {
            let fromBirth = LeapSchedule.buildStates(origin: "2026-06-14", marks: [:], today: "2026-06-14")
            let fromDue = LeapSchedule.buildStates(origin: "2026-07-12", marks: [:], today: "2026-06-14")
            #expect(fromBirth.first?.startsOn == "2026-07-12")
            #expect(fromDue.first?.startsOn == "2026-08-09")
        }
    }

    @Suite("derived status at each window boundary") struct Boundaries {
        // Every bounded leap, at the days that matter: before it opens, the day it opens, the day it
        // closes, and the day after.
        @Test(
            "leap opens on its start day and closes on its end day",
            arguments: LeapSchedule.windows.filter { $0.endDay != nil })
        func boundary(_ window: LeapWindow) throws {
            let end = try #require(window.endDay)
            #expect(statusOn(window.startDay - 1, window.number) == .upcoming)
            #expect(statusOn(window.startDay, window.number) == .ongoing)
            #expect(statusOn(end, window.number) == .ongoing)
            #expect(statusOn(end + 1, window.number) == .past)
        }
    }

    @Suite("open-ended leaps") struct OpenEnded {
        @Test("keeps leap 9 ongoing until leap 10 opens")
        func leap9() {
            #expect(statusOn(448, 9) == .ongoing)
            #expect(statusOn(524, 9) == .ongoing)
            #expect(statusOn(525, 9) == .ongoing)
            #expect(statusOn(526, 9) == .past)
        }

        // Leap 10 has no successor and the source gives it no end; a caregiver's mark closes it.
        @Test("never ages leap 10 out")
        func leap10() {
            #expect(statusOn(525, 10) == .ongoing)
            #expect(statusOn(2000, 10) == .ongoing)
        }

        @Test("reports no end date for the open-ended leaps")
        func noEndDate() {
            let states = LeapSchedule.buildStates(origin: origin, marks: [:], today: dayAfterOrigin(0))
            #expect(state(states, 9)?.endsOn == nil)
            #expect(state(states, 10)?.endsOn == nil)
            #expect(state(states, 1)?.endsOn == dayAfterOrigin(32))
        }
    }

    @Suite("a mark overrides the derived status") struct Marks {
        @Test("makes a leap in progress before its window opens")
        func inProgressEarly() {
            #expect(statusOn(0, 5) == .upcoming)
            #expect(statusOn(0, 5, marks: [5: .inProgress]) == .inProgress)
        }

        @Test("makes a leap completed while its window is still open")
        func completedEarly() {
            #expect(statusOn(190, 5) == .ongoing)
            #expect(statusOn(190, 5, marks: [5: .completed]) == .completed)
        }

        @Test("holds even long after the window has closed")
        func holds() {
            #expect(statusOn(1000, 5) == .past)
            #expect(statusOn(1000, 5, marks: [5: .inProgress]) == .inProgress)
        }

        @Test("leaves unmarked leaps deriving normally")
        func othersDerive() {
            let states = LeapSchedule.buildStates(origin: origin, marks: [5: .completed], today: dayAfterOrigin(190))
            #expect(state(states, 5)?.status == .completed)
            #expect(state(states, 4)?.status == .past)
            #expect(state(states, 6)?.status == .upcoming)
        }
    }

    @Suite("cardLeap") struct Card {
        private func cardOn(_ day: Int, marks: [Int: LeapMark] = [:]) -> LeapState? {
            LeapSchedule.cardLeap(LeapSchedule.buildStates(origin: origin, marks: marks, today: dayAfterOrigin(day)))
        }

        @Test("shows an ongoing leap")
        func ongoing() {
            #expect(cardOn(28)?.number == 1)
        }

        @Test("shows an upcoming leap once it is inside the lookahead")
        func insideLookahead() {
            #expect(cardOn(28 - LeapSchedule.upcomingLookaheadDays)?.number == 1)
        }

        @Test("shows nothing the day before the lookahead opens")
        func beforeLookahead() {
            #expect(cardOn(28 - LeapSchedule.upcomingLookaheadDays - 1) == nil)
        }

        @Test("shows nothing in the gaps between leaps")
        func gap() {
            // Day 100: leap 3 closed on 81, leap 4 opens on 126 — well outside the lookahead.
            #expect(cardOn(100) == nil)
        }

        // Leap 2 runs to day 65 while leap 3 opens on 77, so from day 63 both qualify.
        @Test("prefers the ongoing leap when the next is already upcoming")
        func prefersOngoing() throws {
            let day63 = LeapSchedule.buildStates(origin: origin, marks: [:], today: dayAfterOrigin(63))
            #expect(state(day63, 2)?.status == .ongoing)
            #expect(state(day63, 3)?.status == .upcoming)
            let three = try #require(state(day63, 3))
            #expect(three.daysUntilStart <= LeapSchedule.upcomingLookaheadDays)
            #expect(LeapSchedule.cardLeap(day63)?.number == 2)
        }

        @Test("treats an in-progress mark as ongoing, even before the window")
        func inProgressMark() {
            #expect(cardOn(0, marks: [7: .inProgress])?.number == 7)
        }

        @Test("drops a completed leap even while its window is open")
        func completedDropped() {
            #expect(cardOn(28)?.number == 1)
            #expect(cardOn(28, marks: [1: .completed]) == nil)
        }

        @Test("shows nothing for a newborn, whose first leap is still a fortnight off")
        func newborn() {
            #expect(cardOn(0) == nil)
        }

        // Leap 10 never ages out, so an old-enough baby always has a card unless it is marked.
        @Test("shows leap 10 indefinitely until it is marked completed")
        func leap10() {
            #expect(cardOn(2000)?.number == 10)
            #expect(cardOn(2000, marks: [10: .completed]) == nil)
        }
    }

    @Suite("calendar arithmetic") struct CalendarArithmetic {
        @Test("rolls over months and leap days")
        func leapDay() {
            let states = LeapSchedule.buildStates(origin: "2028-02-20", marks: [:], today: "2028-02-20")
            #expect(states.first?.startsOn == "2028-03-19")
        }

        @Test("counts age across a year boundary")
        func yearBoundary() {
            let states = LeapSchedule.buildStates(origin: "2026-12-20", marks: [:], today: "2027-01-17")
            #expect(states.first?.daysUntilStart == 0)
            #expect(states.first?.status == .ongoing)
        }

        // Both DST transitions fall inside a typical leap timeline. Calendar-date subtraction must
        // not drift by the hour a Stockholm day gains or loses.
        @Test("is unaffected by daylight-saving transitions")
        func dst() {
            let states = LeapSchedule.buildStates(origin: "2026-03-01", marks: [:], today: "2026-03-29")
            #expect(states.first?.daysUntilStart == 0)
            #expect(states.first?.startsOn == "2026-03-29")
        }
    }
}
