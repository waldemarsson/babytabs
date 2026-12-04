import Foundation

/// Every screen the app can show; the router picks one.
nonisolated enum Screen: Equatable, Sendable {
    case launching, unreachable(APIError)
    case signIn, name, household, join, addBaby, invite, home
}

/// The pure decisions behind sign-in and onboarding, mirroring the PWA's `post-login.ts`, `auth.ts`
/// and `BabyForm.svelte`.
nonisolated enum OnboardingRules {
    static let loginCodeLength = 6
    static let inviteCodeLength = 8
    /// The backend's `MaxDueDateOffsetDays` (`BabyEndpoints.TryValidateDueDate`).
    static let maxDueDateOffsetDays = 60
    /// The PWA's year list starts 20 years back.
    static let birthYearsBack = 20

    /// Where a signed-in user belongs, in onboarding order: name, household, first baby, the app.
    static func route(_ me: Me) -> Screen {
        guard me.name != nil else { return .name }
        guard let household = me.household else { return .household }
        return household.babyCount > 0 ? .home : .addBaby
    }

    static func route(afterJoining household: Household) -> Screen {
        household.babies.isEmpty ? .addBaby : .home
    }

    /// A code is six digits and nothing else, so anything else is formatting pasted along with it.
    static func normalizeLoginCode(_ raw: String) -> String {
        String(raw.filter(\.isASCIIDigit).prefix(loginCodeLength))
    }

    static func isCompleteLoginCode(_ code: String) -> Bool {
        code.count == loginCodeLength && code.allSatisfy(\.isASCIIDigit)
    }

    /// The invite code's characters as typed or pasted: uppercased, ASCII letters and digits only,
    /// at most eight. The dash is display, not content.
    static func normalizeInviteCode(_ raw: String) -> String {
        String(raw.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.prefix(inviteCodeLength))
    }

    /// `XXXX-XXXX`, the shape the backend issues and matches; `nil` until all eight are there.
    static func formattedInviteCode(_ characters: String) -> String? {
        guard characters.count == inviteCodeLength else { return nil }
        return "\(characters.prefix(4))-\(characters.suffix(4))"
    }

    static func trimmedName(_ raw: String) -> String? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }

    /// Today in Stockholm, the day the backend validates birth dates against.
    static func today(at instant: Date = .now) -> String {
        AppTimeZone.appDateString(at: instant)
    }

    /// `yyyy-MM-dd` strings sort as dates, so ranges and comparisons need no instant.
    static func birthDateRange(today: String) -> ClosedRange<String> {
        let year = Int(today.prefix(4)) ?? 0
        return String(format: "%04d-01-01", year - birthYearsBack)...today
    }

    static func birthDateError(_ birthDate: String, today: String) -> FlowError? {
        birthDate > today ? .birthDateFuture : nil
    }

    static func dueDateError(_ dueDate: String?, birthDate: String) -> FlowError? {
        guard let dueDate, let due = dayNumber(dueDate), let birth = dayNumber(birthDate) else { return nil }
        return abs(due - birth) > maxDueDateOffsetDays ? .dueDateRange : nil
    }

    /// The request for a valid form, `nil` while anything in it is invalid.
    static func newBaby(name: String, birthDate: String, dueDate: String?, avatarColor: AvatarColor, today: String) -> NewBaby? {
        guard let name = trimmedName(name),
              birthDateRange(today: today).contains(birthDate),
              dueDateError(dueDate, birthDate: birthDate) == nil
        else { return nil }
        return NewBaby(name: name, birthDate: birthDate, dueDate: dueDate, avatarColor: avatarColor)
    }

    private static func dayNumber(_ date: String) -> Int? {
        guard let start = try? AppTimeZone.dayRange(date).start else { return nil }
        // Stockholm midnight is 1–2 hours off a UTC day boundary; rounding absorbs that and DST.
        return Int((start.timeIntervalSince1970 / 86_400).rounded())
    }
}

nonisolated private extension Character {
    var isASCIIDigit: Bool { isASCII && isNumber }
}
