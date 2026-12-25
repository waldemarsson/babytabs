import Foundation
import Testing

@testable import BabyTabsCore

private let today = "2026-11-20"
private typealias F = SleepFixture
private let zone = AppTimeZone.defaultZone
private let event = UUID()
private let babyId = UUID()

private func window(_ from: String, _ to: String) -> PredictedTimeWindow {
    PredictedTimeWindow(windowStart: F.at(today, from), pointEstimate: F.at(today, from), windowEnd: F.at(today, to))
}

private func prediction(_ state: SleepPredictionState, wake: PredictedTimeWindow?) -> SleepPrediction {
    SleepPrediction(
        state: state, confidence: .medium, sampleDays: 10, adjustmentReasons: [], expectedWake: wake,
        remainingNaps: [], generatedAt: F.at(today, "12:00"))
}

private func baby(
    _ name: String = "Elsa", id: UUID = babyId, running start: String? = "14:12", event: UUID = event,
    earlier: [SleepInterval] = [], kind: SleepKind? = nil, prediction: SleepPrediction? = nil
) -> SleepLiveActivityPlanner.Baby {
    let started = start.map { F.at(today, $0) }
    let sleeps = earlier + (started.map { [SleepInterval(start: $0, end: nil, kind: kind)] } ?? [])
    return SleepLiveActivityPlanner.Baby(
        id: id, name: name, running: started.map { (event, $0) }, sleeps: sleeps, prediction: prediction)
}

private func desired(
    _ babies: [SleepLiveActivityPlanner.Baby], at now: String = "14:30", tracks: Bool = true, shows: Bool = true
) -> [SleepLiveActivityDesired] {
    SleepLiveActivityPlanner.desired(
        babies: babies, tracksSleep: tracks, showsPrediction: shows, now: F.at(today, now), zone: zone)
}

struct SleepLiveActivityPlannerTests {
    private let morningNaps = [
        SleepInterval(start: F.at(today, "09:00"), end: F.at(today, "10:00")),
        SleepInterval(start: F.at(today, "11:45"), end: F.at(today, "12:30")),
    ]

    @Test func theThirdNapOfTheDayCountsItselfAndTheEarlierNaps() throws {
        // Last night's sleep (before today's naps) is not a nap and doesn't count.
        let night = SleepInterval(start: F.at("2026-11-19", "19:30"), end: F.at(today, "06:30"))
        let wake = window("15:00", "15:30")
        let plan = desired([baby(earlier: [night] + morningNaps, prediction: prediction(.asleep, wake: wake))])
        let only = try #require(plan.first)
        #expect(plan.count == 1)
        #expect(only.kind == .nap(ordinal: 3))
        #expect(only.eventId == event)
        #expect(only.babyName == "Elsa")
        #expect(only.startedAt == F.at(today, "14:12"))
        #expect(only.expectedWake == wake)
        #expect(only.multipleBabies == false)
    }

    @Test func aSleepAcrossTheNightIsNight() {
        let plan = desired([baby(running: "21:02", earlier: morningNaps)], at: "22:30")
        #expect(plan.first?.kind == .night)
    }

    @Test func thePredictionsNightCallAndTheParentsCallWin() {
        let byPrediction = desired(
            [baby(running: "19:10", prediction: prediction(.nightSleep, wake: nil))], at: "19:20")
        #expect(byPrediction.first?.kind == .night)
        let byParent = desired([baby(running: "21:30", kind: .nap)], at: "22:30")
        #expect(byParent.first?.kind == .nap(ordinal: 1))
    }

    @Test func expectedWakeIsLeftOutWhenOffOrUnknown() {
        let wake = window("15:00", "15:30")
        #expect(desired([baby(prediction: prediction(.asleep, wake: wake))], shows: false).first?.expectedWake == nil)
        #expect(desired([baby(prediction: prediction(.insufficientData, wake: wake))]).first?.expectedWake == nil)
        #expect(desired([baby(prediction: nil)]).first?.expectedWake == nil)
        // Still a Live Activity, with the timer and Stop sleep.
        #expect(desired([baby(prediction: nil)]).count == 1)
    }

    @Test func noLiveActivityWithoutARunningSleepOrSleepTracking() {
        #expect(desired([baby(running: nil)]).isEmpty)
        #expect(desired([baby()], tracks: false).isEmpty)
    }

    @Test func twoBabiesAsleepGetOneEachAndAreNamed() {
        let other = UUID()
        let plan = desired([
            baby("Elsa"), baby("Rowan", id: UUID(), running: "14:20", event: other),
            baby("Ada", id: UUID(), running: nil),
        ])
        #expect(plan.map(\.eventId) == [event, other])
        #expect(plan.map(\.multipleBabies) == [true, true])
    }
}

struct SleepLiveActivityReconcileTests {
    private func want(_ id: UUID, name: String = "Elsa") -> SleepLiveActivityDesired {
        SleepLiveActivityDesired(
            eventId: id, babyId: babyId, babyName: name, startedAt: F.at(today, "14:12"), kind: .nap(ordinal: 1),
            expectedWake: nil, multipleBabies: false)
    }

    @Test func startsMissingUpdatesRunningAndEndsStopped() {
        let running = UUID()
        let new = UUID()
        let stopped = UUID()
        let changes = SleepLiveActivityPlanner.reconcile(
            desired: [want(running, name: "Elsie"), want(new)],
            active: [("a1", running), ("a2", stopped)])
        #expect(changes.start == [want(new)])
        #expect(changes.update.map(\.activityId) == ["a1"])
        #expect(changes.update.map(\.desired) == [want(running, name: "Elsie")])
        #expect(changes.end == ["a2"])
    }

    @Test func aDuplicateForTheSameSleepEnds() {
        let id = UUID()
        let changes = SleepLiveActivityPlanner.reconcile(desired: [want(id)], active: [("a1", id), ("a2", id)])
        #expect(changes.start.isEmpty)
        #expect(changes.update.map(\.activityId) == ["a1"])
        #expect(changes.end == ["a2"])
    }

    @Test func nothingWantedEndsEverything() {
        let changes = SleepLiveActivityPlanner.reconcile(desired: [], active: [("a1", UUID())])
        #expect(changes.end == ["a1"])
        #expect(changes.start.isEmpty && changes.update.isEmpty)
    }

    @Test func anExpiredCardGoesUnlessItsRunningSleepHasNoOther() {
        let replaced = UUID()
        let alone = UUID()
        let changes = SleepLiveActivityPlanner.reconcile(
            desired: [want(replaced), want(alone)], active: [("a1", replaced)],
            expired: [("e1", replaced), ("e2", alone), ("e3", UUID())])
        #expect(changes.end == ["e1", "e3"])
        #expect(changes.update.map(\.activityId) == ["a1"])
        #expect(changes.start == [want(alone)])
    }
}

struct SleepLiveActivityWakeTrackTests {
    @Test func theBandStartsWhereTheWindowOpens() {
        let start = F.at(today, "14:00")
        #expect(
            SleepLiveActivityWakeTrack.windowStartFraction(startedAt: start, window: window("15:00", "16:00")) == 0.5)
    }

    @Test func aWindowOpenedBeforeTheSleepCoversTheWholeBar() {
        let start = F.at(today, "15:30")
        #expect(SleepLiveActivityWakeTrack.windowStartFraction(startedAt: start, window: window("15:00", "16:00")) == 0)
    }

    @Test func aWindowEndedBeforeTheSleepHasNoBar() {
        let start = F.at(today, "16:30")
        #expect(
            SleepLiveActivityWakeTrack.windowStartFraction(startedAt: start, window: window("15:00", "16:00")) == nil)
    }
}

struct SleepLiveActivityDeepLinkTests {
    @Test func roundTripsTheBabyId() throws {
        let id = UUID()
        let url = SleepLiveActivityDeepLink.url(babyId: id)
        #expect(url.absoluteString == "babytabs://sleep/\(id.uuidString)")
        #expect(SleepLiveActivityDeepLink.babyId(from: url) == id)
    }

    @Test(arguments: [
        "babytabs://sleep/not-a-uuid", "babytabs://feed/6F9619FF-8B86-D011-B42D-00CF4FC964FF",
        "https://sleep/6F9619FF-8B86-D011-B42D-00CF4FC964FF", "babytabs://sleep/6F9619FF-8B86-D011-B42D-00CF4FC964FF/x",
        "babytabs://sleep",
    ])
    func rejectsOtherLinks(_ raw: String) throws {
        #expect(SleepLiveActivityDeepLink.babyId(from: try #require(URL(string: raw))) == nil)
    }
}
