import BabyTabsCore
import Foundation
import Testing

@testable import BabyTabs

// The Development copy (`DevelopmentFormat`, String Catalog); the rules are in BabyTabsCoreTests.

@Suite struct DevelopmentFormatTests {
    let en = DevelopmentFormat(language: "en")
    let sv = DevelopmentFormat(language: "sv")
    private let fixedNow = APIDate.parse("2026-07-30T10:00:00Z")!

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

    @Test func theCrossSaysWhatItHides() {
        let week = DevelopmentNotes.all[10]
        let month = DevelopmentNotes.all[41]
        #expect([week, month, nil].map(en.hideLine) == ["Hide this week", "Hide this month", "Hide"])
        #expect([week, month, nil].map(sv.hideLine) == ["Dölj den här veckan", "Dölj den här månaden", "Dölj"])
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

    @Test func theHeadingSaysWhichWeekOrMonthItIs() {
        let week = DevelopmentNotes.all[10]
        let month = DevelopmentNotes.all[41]
        #expect(en.nowHeading(week) == "Now, week 10")
        #expect(sv.nowHeading(week) == "Nu, vecka 10")
        #expect(en.nowHeading(month) == "Now, month 14")
        #expect(sv.nowHeading(month) == "Nu, månad 14")
        // A leap without a note.
        #expect(en.nowHeading(nil) == "Now")
        #expect(sv.nowHeading(nil) == "Nu")
    }

    @Test func aLeapsRightSideFollowsItsStatus() {
        func leap(_ number: Int, _ status: LeapStatus) -> LeapState {
            LeapState(number: number, status: status, startsOn: "2026-07-29", endsOn: nil, daysUntilStart: 0)
        }
        let cases: [(LeapState, en: String, sv: String)] = [
            (leap(4, .upcoming), "Week 18", "Vecka 18"),
            (leap(8, .upcoming), "Month 12", "Månad 12"),
            (leap(4, .ongoing), "Happening now", "Pågår nu"),
            (leap(4, .inProgress), "In progress", "Pågår"),
            (leap(4, .past), "Passed", "Passerat"),
            (leap(4, .completed), "Done", "Klart"),
        ]
        for (state, english, swedish) in cases {
            #expect(en.status(state) == english)
            #expect(sv.status(state) == swedish)
        }
    }

    /// SWF-184 AC5: the error belongs to the leap whose button was tapped, until the next try.
    @Test @MainActor func aFailedMarkNamesItsLeap() async throws {
        let env = try LocalTestEnv(now: { fixedNow })
        let baby = try env.seedBaby()
        let store = DevelopmentStore(session: env.session, babyId: baby.id, clock: { fixedNow })
        await store.load()
        // The store refuses a leap that doesn't exist.
        await store.cycle(
            LeapState(number: 11, status: .past, startsOn: "2026-07-29", endsOn: nil, daysUntilStart: 0))
        #expect(store.failedLeap == 11)
        #expect(store.records.isEmpty)

        let leap = try #require(store.overview?.upcoming.compactMap(\.leap).first)
        await store.cycle(leap)
        #expect(store.failedLeap == nil)
        #expect(store.overview?.running.map(\.number).contains(leap.number) == true)
    }
}

extension DevelopmentRow {
    fileprivate var leap: LeapState? {
        if case .leap(let state) = self { state } else { nil }
    }
}
