import Foundation
import Testing

@testable import BabyTabsCore

// AC2: a case-by-case port of `frontend/src/lib/development-notes.test.ts`.

private let origin = "2026-01-01"

/// The Stockholm calendar date `days` after `from` — how these tests express a baby's age.
private func dayAfterOrigin(_ days: Int, _ from: String = origin) -> String {
    LeapSchedule.addDays(from, days) ?? ""
}

/// The entry current at a given age, by key — nil once the catalogue has nothing to say.
private func keyOnDay(_ day: Int) -> String? {
    DevelopmentNotes.current(DevelopmentNotes.buildStates(origin: origin, today: dayAfterOrigin(day)))?.note.key
}

private let lastNote = DevelopmentNotes.all.last ?? DevelopmentNote(key: "", unit: .week, value: 0, fromDay: 0)

@Suite struct DevelopmentNotesTests {
    @Suite("the catalogue") struct Catalogue {
        @Test("has 52 entries")
        func count() {
            #expect(DevelopmentNotes.all.count == 52)
        }

        @Test("runs weekly through week 26, fortnightly to week 50, then monthly to month 24")
        func bands() {
            let weekly = DevelopmentNotes.all.filter { $0.unit == .week }.map(\.value)
            let monthly = DevelopmentNotes.all.filter { $0.unit == .month }.map(\.value)
            #expect(weekly == Array(0...26) + [28, 30, 32, 34, 36, 38, 40, 42, 44, 46, 48, 50])
            #expect(monthly == Array(12...24))
        }

        @Test("places weekly anchors seven days apart and monthly ones on the mean month")
        func anchors() throws {
            let notes = DevelopmentNotes.all
            try #require(notes.count == 52)
            #expect(notes[0].fromDay == 0)
            #expect(notes[26].fromDay == 182)
            #expect(notes[27].fromDay == 196)
            #expect(notes[38].fromDay == 350)
            #expect(notes[39].fromDay == 365)
            #expect(lastNote.fromDay == 731)
        }

        @Test("never repeats or reverses a day, so exactly one entry can be current")
        func ascending() {
            let days = DevelopmentNotes.all.map(\.fromDay)
            #expect(days == days.sorted())
            #expect(Set(days).count == days.count)
        }

        @Test("keys every entry by its own unit and value")
        func keys() {
            #expect(DevelopmentNotes.all.dropFirst(9).first?.key == "week9")
            #expect(DevelopmentNotes.all.last?.key == "month24")
            #expect(Set(DevelopmentNotes.all.map(\.key)).count == 52)
        }
    }

    @Suite("which entry is current") struct Current {
        @Test("turns over on the day an anchor is reached, not the day before")
        func turnsOver() {
            #expect(keyOnDay(62) == "week8")
            #expect(keyOnDay(63) == "week9")
        }

        @Test("starts at week 0 on the day the origin is reached")
        func weekZero() {
            #expect(keyOnDay(0) == "week0")
        }

        @Test("crosses the weekly-to-fortnightly seam at day 196")
        func fortnightlySeam() {
            #expect(keyOnDay(195) == "week26")
            #expect(keyOnDay(196) == "week28")
        }

        @Test("crosses the fortnightly-to-monthly seam at day 365")
        func monthlySeam() {
            #expect(keyOnDay(364) == "week50")
            #expect(keyOnDay(365) == "month12")
        }

        @Test("keeps the last entry for a month, then retires the catalogue")
        func retires() {
            #expect(keyOnDay(lastNote.fromDay) == "month24")
            #expect(keyOnDay(lastNote.fromDay + DevelopmentNotes.lastNoteDurationDays - 1) == "month24")
            #expect(keyOnDay(lastNote.fromDay + DevelopmentNotes.lastNoteDurationDays) == nil)
            #expect(keyOnDay(760) == "month24")
            #expect(keyOnDay(761) == nil)
        }

        @Test("has nothing current for a baby born ahead of its due date")
        func beforeOrigin() {
            #expect(keyOnDay(-1) == nil)
            #expect(keyOnDay(-30) == nil)
        }
    }

    @Suite("the statuses around the current entry") struct Statuses {
        @Test("marks everything earlier past and everything later upcoming")
        func aroundCurrent() {
            let statuses = DevelopmentNotes.buildStates(origin: origin, today: dayAfterOrigin(63)).map(\.status)
            #expect(Array(statuses.prefix(9)) == Array(repeating: .past, count: 9))
            #expect(statuses.count == 52)
            #expect(statuses.dropFirst(9).first == .current)
            #expect(Array(statuses.dropFirst(10)) == Array(repeating: .upcoming, count: 42))
        }

        @Test("calls every entry upcoming before the origin")
        func allUpcoming() {
            let states = DevelopmentNotes.buildStates(origin: origin, today: dayAfterOrigin(-1))
            #expect(!states.isEmpty)
            #expect(states.allSatisfy { $0.status == .upcoming })
        }

        @Test("calls every entry past once the catalogue has retired")
        func allPast() {
            let states = DevelopmentNotes.buildStates(origin: origin, today: dayAfterOrigin(761))
            #expect(!states.isEmpty)
            #expect(states.allSatisfy { $0.status == .past })
        }
    }

    @Suite("the origin") struct Origin {
        @Test("shifts the whole catalogue, so a due date four weeks later moves every entry four weeks")
        func shifts() {
            let later = "2026-01-29"
            let onBirthDate = DevelopmentNotes.buildStates(origin: origin, today: dayAfterOrigin(63))
            let onDueDate = DevelopmentNotes.buildStates(origin: later, today: dayAfterOrigin(63))
            #expect(DevelopmentNotes.current(onBirthDate)?.note.key == "week9")
            #expect(DevelopmentNotes.current(onDueDate)?.note.key == "week5")
            #expect(
                onDueDate.dropFirst(9).first?.startsOn
                    == dayAfterOrigin(DevelopmentNotes.all.dropFirst(9).first?.fromDay ?? -1, later))
        }

        @Test("reports the calendar date each entry opens on")
        func startsOn() {
            let states = DevelopmentNotes.buildStates(origin: origin, today: dayAfterOrigin(0))
            #expect(states.first?.startsOn == "2026-01-01")
            #expect(states.dropFirst(9).first?.startsOn == "2026-03-05")
        }
    }
}
