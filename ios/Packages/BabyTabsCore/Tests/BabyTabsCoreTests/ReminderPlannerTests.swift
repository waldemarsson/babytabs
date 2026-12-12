import Foundation
import Testing

@testable import BabyTabsCore

/// SWF-69: which calm local reminders the app wants pending.
struct ReminderPlannerTests {
    typealias F = SleepFixture
    static let day = "2026-12-11"
    static let elsa = UUID(uuidString: "00000000-0000-0000-0000-00000000E15A")!
    static let max = UUID(uuidString: "00000000-0000-0000-0000-0000000000AA")!
    let now = F.at(day, "12:00")
    let everything = ReminderSettings(napHeadsUp: true, bedtime: true, vitaminD: true)

    /// Awake since 10:15 with the next nap window at 13:00–13:30 and bedtime 19:00–19:30.
    static func baby(
        _ id: UUID = elsa, name: String = "Elsa", state: SleepPredictionState = .awake, napAt: String? = "13:00",
        bedtimeAt: String? = "19:00", wokeAt: String = "10:15", running: Bool = false, dosed: Bool = false
    ) -> ReminderBaby {
        let window = { (start: String) -> (Date, Date) in (F.at(day, start), F.at(day, start).addingTimeInterval(1800))
        }
        let nap = napAt.map(window).map {
            PredictedNap(
                windowStart: $0.0, pointEstimate: $0.0, windowEnd: $0.1, durationMinMinutes: 40,
                durationMedianMinutes: 60, durationMaxMinutes: 80)
        }
        let bedtime = bedtimeAt.map(window).map {
            PredictedTimeWindow(windowStart: $0.0, pointEstimate: $0.0, windowEnd: $0.1)
        }
        let prediction = SleepPrediction(
            state: state, confidence: .high, sampleDays: 30, adjustmentReasons: [], nextNap: nap, remainingNaps: [],
            projectedBedtime: bedtime, generatedAt: F.at(day, "12:00"))
        var sleeps = [F.sleep(day, "09:00", wokeAt)]
        if running { sleeps.append(F.sleep(day, "11:50", nil)) }
        return ReminderBaby(id: id, name: name, sleeps: sleeps, prediction: prediction, vitaminDLoggedToday: dosed)
    }

    func plan(
        _ settings: ReminderSettings? = nil, preferences: HouseholdPreferences? = .default, napPrediction: Bool = true,
        babies: [ReminderBaby] = [baby()], ledger: [String: ReminderLedgerEntry] = [:], at: Date? = nil,
        reserved: Int = 0
    ) -> ReminderPlan {
        ReminderPlanner.plan(
            settings: settings ?? everything, preferences: preferences, showsNapPrediction: napPrediction,
            babies: babies, ledger: ledger, now: at ?? now, reservedSlots: reserved)
    }

    func ids(_ plan: ReminderPlan, _ kind: ReminderKind) -> [String] {
        plan.requests.filter { $0.kind == kind }.map(\.id)
    }

    // MARK: Nap heads-up

    @Test(arguments: [15, 20, 30])
    func napFiresLeadMinutesBeforeTheWindow(lead: Int) {
        let request = plan(ReminderSettings(napHeadsUp: true, napLeadMinutes: lead)).requests.first
        #expect(request?.id == "nap.\(Self.elsa.uuidString)")
        #expect(request?.fireDate == F.at(Self.day, "13:00").addingTimeInterval(-Double(lead) * 60))
        #expect(request?.window?.windowStart == F.at(Self.day, "13:00"))
    }

    @Test func napSkippedWhenTheFireTimeHasPassed() {
        #expect(ids(plan(at: F.at(Self.day, "12:45")), .nap).isEmpty)
    }

    @Test func napSkippedWhileASleepRuns() {
        #expect(ids(plan(babies: [Self.baby(state: .asleep, running: true)]), .nap).isEmpty)
        #expect(ids(plan(babies: [Self.baby(state: .asleep, running: true)]), .bedtime).isEmpty)
    }

    @Test func napSkippedAtNightAndDuringANightWaking() {
        #expect(ids(plan(babies: [Self.baby(state: .nightSleep, running: true)]), .nap).isEmpty)
        // A night waking is awake with no next nap.
        #expect(ids(plan(babies: [Self.baby(napAt: nil, bedtimeAt: nil)]), .nap).isEmpty)
    }

    @Test func napSkippedWithoutANextNap() {
        #expect(ids(plan(babies: [Self.baby(napAt: nil)]), .nap).isEmpty)
        #expect(ids(plan(babies: [Self.baby(state: .insufficientData)]), .nap).isEmpty)
    }

    @Test func sleepRemindersNeedSleepTrackingAndNapPrediction() {
        var noSleep = HouseholdPreferences.default
        noSleep.trackSleep = false
        let off = plan(preferences: noSleep)
        #expect(ids(off, .nap).isEmpty && ids(off, .bedtime).isEmpty)
        let hidden = plan(napPrediction: false)
        #expect(ids(hidden, .nap).isEmpty && ids(hidden, .bedtime).isEmpty)
        #expect(ids(plan(ReminderSettings(napHeadsUp: false, bedtime: true)), .nap).isEmpty)
    }

    @Test func napFiresOncePerAwakePeriod() {
        let first = plan()
        // 12:45: the 12:40 heads-up fired; the window then moved to 13:30, same wake.
        let later = plan(babies: [Self.baby(napAt: "13:30")], ledger: first.ledger, at: F.at(Self.day, "12:45"))
        #expect(ids(later, .nap).isEmpty)
        // After the next nap (a new wake), a new heads-up.
        let next = plan(
            babies: [Self.baby(napAt: "16:00", wokeAt: "14:00")], ledger: first.ledger, at: F.at(Self.day, "14:05"))
        #expect(next.requests.first { $0.kind == .nap }?.fireDate == F.at(Self.day, "15:40"))
    }

    @Test func napFollowsAPredictionThatMovesBeforeItFires() {
        let first = plan()
        let moved = plan(babies: [Self.baby(napAt: "13:20")], ledger: first.ledger, at: F.at(Self.day, "12:10"))
        #expect(moved.requests.first { $0.kind == .nap }?.fireDate == F.at(Self.day, "13:00"))
    }

    // MARK: Bedtime wind-down

    @Test func bedtimeFiresThirtyMinutesBeforeTheWindow() {
        let request = plan(ReminderSettings(bedtime: true)).requests.first
        #expect(request?.id == "bedtime.\(Self.elsa.uuidString)")
        #expect(request?.fireDate == F.at(Self.day, "18:30"))
        #expect(ids(plan(ReminderSettings(bedtime: true), babies: [Self.baby(bedtimeAt: nil)]), .bedtime).isEmpty)
        #expect(ids(plan(ReminderSettings(bedtime: true), at: F.at(Self.day, "18:31")), .bedtime).isEmpty)
    }

    @Test func bedtimeFiresOncePerDay() {
        let first = plan(ReminderSettings(bedtime: true))
        let later = plan(
            ReminderSettings(bedtime: true), babies: [Self.baby(bedtimeAt: "19:45", wokeAt: "17:00")],
            ledger: first.ledger, at: F.at(Self.day, "18:40"))
        #expect(ids(later, .bedtime).isEmpty)
    }

    // MARK: Vitamin D

    @Test func vitaminDOnTheNextSevenDaysAtTheChosenMinute() {
        let settings = ReminderSettings(vitaminD: true, vitaminDMinute: 13 * 60 + 30)
        let requests = plan(settings).requests
        #expect(requests.count == 7)
        #expect(requests.first?.id == "vitamind.\(Self.elsa.uuidString).2026-12-11")
        #expect(requests.first?.fireDate == F.at(Self.day, "13:30"))
        #expect(requests.last?.id == "vitamind.\(Self.elsa.uuidString).2026-12-17")
        #expect(requests.last?.fireDate == F.at("2026-12-17", "13:30"))
    }

    @Test func vitaminDKeepsStockholmWallTimeAcrossDST() {
        let spring = F.at("2026-03-27", "12:00")
        let requests = plan(ReminderSettings(vitaminD: true), at: spring).requests
        #expect(requests.map(\.fireDate).contains(F.at("2026-03-30", "09:00")))
    }

    @Test func vitaminDTodayDroppedOnceLoggedOrPassed() {
        let logged = plan(ReminderSettings(vitaminD: true), babies: [Self.baby(dosed: true)]).requests
        #expect(logged.count == 6 && logged.first?.id.hasSuffix("2026-12-12") == true)
        // 12:00 is after 09:00: today is skipped, tomorrow onward scheduled.
        let passed = plan(ReminderSettings(vitaminD: true, vitaminDMinute: 9 * 60)).requests
        #expect(passed.count == 6 && passed.first?.id.hasSuffix("2026-12-12") == true)
    }

    @Test func vitaminDNeedsVitaminDTracking() {
        var prefs = HouseholdPreferences.default
        prefs.trackVitaminD = false
        #expect(plan(ReminderSettings(vitaminD: true), preferences: prefs).requests.isEmpty)
    }

    // MARK: Households

    @Test func allOffSchedulesNothing() {
        #expect(plan(ReminderSettings()).requests.isEmpty)
    }

    @Test func perBabyIdsAndNoRequestsRepeat() {
        let two = plan(babies: [Self.baby(), Self.baby(Self.max, name: "Max", napAt: "14:00")])
        let all = two.requests.map(\.id)
        #expect(Set(all).count == all.count)
        #expect(all.contains("nap.\(Self.max.uuidString)") && all.contains("nap.\(Self.elsa.uuidString)"))
        #expect(two.requests.allSatisfy { $0.multipleBabies })
        #expect(plan().requests.allSatisfy { !$0.multipleBabies })
    }

    @Test func cappedAtSixtyFourNearestSleepFirst() {
        let babies = (0..<10).map { Self.baby(UUID(), name: "Baby \($0)") }
        let capped = plan(babies: babies, reserved: 2)
        #expect(capped.requests.count == ReminderPlanner.maxPending - 2)
        #expect(capped.requests.prefix(20).allSatisfy { $0.kind.isSleep })
        let vitaminD = capped.requests.filter { $0.kind == .vitaminD }
        #expect(vitaminD.map(\.fireDate) == vitaminD.map(\.fireDate).sorted())
        #expect(vitaminD.last?.id.hasSuffix("2026-12-16") == true)
    }

    @Test func ledgerForgetsBabiesNoLongerInTheHousehold() {
        let first = plan()
        #expect(plan(babies: [], ledger: first.ledger).ledger.isEmpty)
    }

    // MARK: Ids and moot reminders

    @Test func idsRoundTrip() {
        let id = Self.elsa
        #expect(ReminderPlanner.parse("nap.\(id.uuidString)")?.kind == .nap)
        #expect(ReminderPlanner.parse("vitamind.\(id.uuidString).2026-12-11")?.date == "2026-12-11")
        #expect(ReminderPlanner.parse(ReminderPlanner.snoozeId(.bedtime, babyId: id))?.snooze == true)
        #expect(ReminderPlanner.parse("vitamind.\(id.uuidString)") == nil)
        #expect(ReminderPlanner.parse("other.thing") == nil)
    }

    @Test func mootOnceTheSleepStartsOrTheDoseIsLogged() {
        let napId = ReminderPlanner.id(.nap, babyId: Self.elsa)
        let todayDose = ReminderPlanner.id(.vitaminD, babyId: Self.elsa, date: Self.day)
        let snoozedDose = ReminderPlanner.snoozeId(.vitaminD, babyId: Self.elsa)
        #expect(!ReminderPlanner.isMoot(napId, babies: [Self.baby()], now: now))
        #expect(ReminderPlanner.isMoot(napId, babies: [Self.baby(running: true)], now: now))
        #expect(ReminderPlanner.isMoot(napId, babies: [], now: now))
        #expect(!ReminderPlanner.isMoot(todayDose, babies: [Self.baby()], now: now))
        #expect(ReminderPlanner.isMoot(todayDose, babies: [Self.baby(dosed: true)], now: now))
        #expect(ReminderPlanner.isMoot(snoozedDose, babies: [Self.baby(dosed: true)], now: now))
        // Yesterday's delivered reminder isn't touched by today's dose.
        let yesterday = ReminderPlanner.id(.vitaminD, babyId: Self.elsa, date: "2026-12-10")
        #expect(!ReminderPlanner.isMoot(yesterday, babies: [Self.baby(dosed: true)], now: now))
    }
}
