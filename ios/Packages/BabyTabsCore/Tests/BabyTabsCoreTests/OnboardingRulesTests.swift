import Foundation
import Testing

@testable import BabyTabsCore

private func household(babies: Int) -> Household {
    Household(
        id: UUID(), inviteCode: "",
        babies: (0..<babies).map {
            Baby(id: UUID(), name: "Baby \($0)", birthDate: "2026-07-01", avatarColor: .sage)
        })
}

struct RouteTests {
    @Test func missingCaregiverNameGoesToNameStep() {
        #expect(OnboardingRules.route(caregiverName: nil, household: household(babies: 1)) == .name)
        #expect(OnboardingRules.route(caregiverName: nil, household: nil) == .name)
    }

    /// SWF-198 AC1.
    @Test func namedCaregiverWithoutHouseholdChooses() {
        #expect(OnboardingRules.route(caregiverName: "Alex", household: nil) == .start)
    }

    /// SWF-198 AC9–AC11: joining takes the place of setup's screens, never of the name or Today.
    @Test func joiningReplacesSetup() {
        func route(_ name: String?, _ household: Household?) -> Screen {
            OnboardingRules.route(caregiverName: name, household: household, isJoining: true)
        }
        #expect(route(nil, nil) == .name)
        #expect(route("Alex", nil) == .joining)
        #expect(route("Alex", household(babies: 0)) == .joining)
        #expect(route("Alex", household(babies: 1)) == .home)
    }

    @Test func householdWithoutBabiesGoesToAddBaby() {
        #expect(OnboardingRules.route(caregiverName: "Alex", household: household(babies: 0)) == .addBaby)
    }

    @Test func householdWithBabiesGoesHome() {
        #expect(OnboardingRules.route(caregiverName: "Alex", household: household(babies: 1)) == .home)
    }
}

struct InputRuleTests {
    @Test(arguments: [("  Ann ", "Ann"), ("Ann", "Ann")])
    func namesAreTrimmed(raw: String, expected: String) {
        #expect(OnboardingRules.trimmedName(raw) == expected)
    }

    @Test(arguments: ["", "   ", "\n"])
    func blankNamesAreRejected(raw: String) {
        #expect(OnboardingRules.trimmedName(raw) == nil)
    }
}

struct BabyDateRuleTests {
    private let today = "2026-12-04"

    @Test func birthDateRangeRunsFromTwentyYearsBackToToday() {
        let range = OnboardingRules.birthDateRange(today: today)
        #expect(range.lowerBound == "2006-01-01")
        #expect(range.upperBound == today)
    }

    @Test(
        arguments: [("2026-12-05", FlowError.birthDateFuture), ("2027-01-01", .birthDateFuture)]
            as [(String, FlowError)])
    func aFutureBirthDateIsAnError(birthDate: String, expected: FlowError) {
        #expect(OnboardingRules.birthDateError(birthDate, today: today) == expected)
    }

    @Test(arguments: ["2026-12-04", "2026-01-01", "2006-01-01"])
    func todayAndThePastAreFine(birthDate: String) {
        #expect(OnboardingRules.birthDateError(birthDate, today: today) == nil)
    }

    @Test func todayIsTheStockholmDay() {
        // 23:30 UTC on 3 December is 00:30 on 4 December in Stockholm.
        let instant = Date(timeIntervalSince1970: 1_796_340_600)
        #expect(OnboardingRules.today(at: instant) == "2026-12-04")
    }

    @Test(arguments: [("2026-10-01", "2026-11-30"), ("2026-10-01", "2026-08-02"), ("2026-10-01", "2026-10-01")])
    func aDueDateWithinSixtyDaysIsFine(birthDate: String, dueDate: String) {
        #expect(OnboardingRules.dueDateError(dueDate, birthDate: birthDate) == nil)
    }

    @Test(arguments: [("2026-10-01", "2026-12-01"), ("2026-10-01", "2026-08-01")])
    func aDueDateMoreThanSixtyDaysAwayIsAnError(birthDate: String, dueDate: String) {
        #expect(OnboardingRules.dueDateError(dueDate, birthDate: birthDate) == .dueDateRange)
    }

    @Test func noDueDateIsFine() {
        #expect(OnboardingRules.dueDateError(nil, birthDate: "2026-10-01") == nil)
    }

    @Test func aClearedDueDateIsSentAsNull() {
        let baby = OnboardingRules.newBaby(
            name: " Elsa ", birthDate: "2026-10-01", dueDate: nil, avatarColor: .peach, today: today)
        #expect(baby == NewBaby(name: "Elsa", birthDate: "2026-10-01", dueDate: nil, avatarColor: .peach))
    }

    @Test func anInvalidFormBuildsNoBaby() {
        #expect(
            OnboardingRules.newBaby(name: " ", birthDate: "2026-10-01", dueDate: nil, avatarColor: .sage, today: today)
                == nil)
        #expect(
            OnboardingRules.newBaby(
                name: "Elsa", birthDate: "2026-12-05", dueDate: nil, avatarColor: .sage, today: today) == nil)
        #expect(
            OnboardingRules.newBaby(
                name: "Elsa", birthDate: "2005-12-31", dueDate: nil, avatarColor: .sage, today: today) == nil)
        #expect(
            OnboardingRules.newBaby(
                name: "Elsa", birthDate: "2026-10-01", dueDate: "2026-12-01", avatarColor: .sage, today: today) == nil)
    }
}
