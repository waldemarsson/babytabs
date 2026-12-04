import Foundation
import Testing
@testable import BabyTabs

private func me(name: String? = "Someone", household: HouseholdSummary? = HouseholdSummary(id: UUID(), memberCount: 1, babyCount: 1)) -> Me {
    Me(id: UUID(), email: "someone@example.com", name: name, language: "en", household: household)
}

private func household(babies: Int) -> Household {
    Household(id: UUID(), inviteCode: "ABCD-EFGH", babies: (0..<babies).map {
        Baby(id: UUID(), name: "Baby \($0)", birthDate: "2026-07-01", avatarColor: .sage)
    })
}

// AC8: the cases of frontend/src/lib/post-login.test.ts.
struct RouteTests {
    @Test func aUserWithoutANameGoesToTheNameStep() {
        #expect(OnboardingRules.route(me(name: nil)) == .name)
    }

    @Test func aNamedUserWithoutAHouseholdGoesToTheHouseholdStep() {
        #expect(OnboardingRules.route(me(household: nil)) == .household)
    }

    @Test func aHouseholdWithoutBabiesGoesToAddBaby() {
        #expect(OnboardingRules.route(me(household: HouseholdSummary(id: UUID(), memberCount: 1, babyCount: 0))) == .addBaby)
    }

    @Test func aFullyOnboardedUserGoesHome() {
        #expect(OnboardingRules.route(me()) == .home)
    }

    @Test func theNameStepComesBeforeTheHouseholdStep() {
        #expect(OnboardingRules.route(me(name: nil, household: nil)) == .name)
    }

    @Test func joiningAHouseholdWithABabyGoesHome() {
        #expect(OnboardingRules.route(afterJoining: household(babies: 1)) == .home)
    }

    @Test func joiningAHouseholdWithoutBabiesGoesToAddBaby() {
        #expect(OnboardingRules.route(afterJoining: household(babies: 0)) == .addBaby)
    }
}

// AC9
struct InputRuleTests {
    @Test(arguments: [(" 123 456", "123456"), ("123-456", "123456"), ("abc123456789", "123456"), ("12", "12"), ("", "")])
    func loginCodeKeepsTheFirstSixDigits(raw: String, expected: String) {
        #expect(OnboardingRules.normalizeLoginCode(raw) == expected)
    }

    @Test(arguments: [("123456", true), ("12345", false), ("", false)])
    func signInNeedsSixDigits(code: String, enabled: Bool) {
        #expect(OnboardingRules.isCompleteLoginCode(code) == enabled)
    }

    @Test(arguments: [
        ("abcd efgh", "ABCDEFGH"), ("abcd-efgh", "ABCDEFGH"), ("ABCDEFGH", "ABCDEFGH"),
        (" ab cd ", "ABCD"), ("abcdefgh123", "ABCDEFGH"), ("åb-ç", "B"),
    ])
    func inviteCodeKeepsUppercaseLettersAndDigits(raw: String, expected: String) {
        #expect(OnboardingRules.normalizeInviteCode(raw) == expected)
    }

    @Test func inviteCodeIsSentWithTheDashOnlyWhenComplete() {
        #expect(OnboardingRules.formattedInviteCode(OnboardingRules.normalizeInviteCode("abcd efgh")) == "ABCD-EFGH")
        #expect(OnboardingRules.formattedInviteCode("ABCDEFG") == nil)
    }

    @Test(arguments: [("  Ann ", "Ann"), ("Ann", "Ann")])
    func namesAreTrimmed(raw: String, expected: String) {
        #expect(OnboardingRules.trimmedName(raw) == expected)
    }

    @Test(arguments: ["", "   ", "\n"])
    func blankNamesAreRejected(raw: String) {
        #expect(OnboardingRules.trimmedName(raw) == nil)
    }
}

// AC9
struct BabyDateRuleTests {
    private let today = "2026-12-04"

    @Test func birthDateRangeRunsFromTwentyYearsBackToToday() {
        let range = OnboardingRules.birthDateRange(today: today)
        #expect(range.lowerBound == "2006-01-01")
        #expect(range.upperBound == today)
    }

    @Test(arguments: [("2026-12-05", FlowError.birthDateFuture), ("2027-01-01", .birthDateFuture)] as [(String, FlowError)])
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
        let baby = OnboardingRules.newBaby(name: " Elsa ", birthDate: "2026-10-01", dueDate: nil, avatarColor: .peach, today: today)
        #expect(baby == NewBaby(name: "Elsa", birthDate: "2026-10-01", dueDate: nil, avatarColor: .peach))
    }

    @Test func anInvalidFormBuildsNoBaby() {
        #expect(OnboardingRules.newBaby(name: " ", birthDate: "2026-10-01", dueDate: nil, avatarColor: .sage, today: today) == nil)
        #expect(OnboardingRules.newBaby(name: "Elsa", birthDate: "2026-12-05", dueDate: nil, avatarColor: .sage, today: today) == nil)
        #expect(OnboardingRules.newBaby(name: "Elsa", birthDate: "2005-12-31", dueDate: nil, avatarColor: .sage, today: today) == nil)
        #expect(OnboardingRules.newBaby(name: "Elsa", birthDate: "2026-10-01", dueDate: "2026-12-01", avatarColor: .sage, today: today) == nil)
    }
}
