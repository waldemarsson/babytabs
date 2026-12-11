import BabyTabsCore
import Foundation
import Testing

@testable import BabyTabs

// The Development copy (`DevelopmentFormat`, String Catalog); the rules are in BabyTabsCoreTests.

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
