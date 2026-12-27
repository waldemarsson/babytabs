import Foundation

/// Every screen the app can show; the router picks one.
public enum Screen: Equatable, Sendable {
    case launching, name
    /// Join a household or start a new one.
    case start
    case joining, addBaby, home
}

/// The pure decisions behind local onboarding and baby validation (`BabyForm.svelte`).
public enum OnboardingRules {
    /// The backend's `MaxDueDateOffsetDays` (`BabyEndpoints.TryValidateDueDate`).
    public static let maxDueDateOffsetDays = 60
    /// The PWA's year list starts 20 years back.
    public static let birthYearsBack = 20

    /// Where the app belongs on launch or after a change. `isJoining`: a shared household is on its way.
    public static func route(caregiverName: String?, household: Household?, isJoining: Bool = false) -> Screen {
        guard caregiverName != nil else { return .name }
        if let household, !household.babies.isEmpty { return .home }
        if isJoining { return .joining }
        return household == nil ? .start : .addBaby
    }

    public static func trimmedName(_ raw: String) -> String? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }

    /// Today in Stockholm, the day birth dates are validated against.
    public static func today(at instant: Date = .now) -> String {
        AppTimeZone.appDateString(at: instant)
    }

    /// `yyyy-MM-dd` strings sort as dates, so ranges and comparisons need no instant.
    public static func birthDateRange(today: String) -> ClosedRange<String> {
        let year = Int(today.prefix(4)) ?? 0
        return String(format: "%04d-01-01", year - birthYearsBack)...today
    }

    public static func birthDateError(_ birthDate: String, today: String) -> FlowError? {
        birthDate > today ? .birthDateFuture : nil
    }

    public static func dueDateError(_ dueDate: String?, birthDate: String) -> FlowError? {
        guard let dueDate, let due = dayNumber(dueDate), let birth = dayNumber(birthDate) else { return nil }
        return abs(due - birth) > maxDueDateOffsetDays ? .dueDateRange : nil
    }

    /// The request for a valid form, `nil` while anything in it is invalid.
    public static func newBaby(
        name: String, birthDate: String, dueDate: String?, avatarColor: AvatarColor, today: String,
        nightWindow: NightWindow = .default
    )
        -> NewBaby?
    {
        guard let name = trimmedName(name),
            birthDateRange(today: today).contains(birthDate),
            dueDateError(dueDate, birthDate: birthDate) == nil
        else { return nil }
        return NewBaby(
            name: name, birthDate: birthDate, dueDate: dueDate, avatarColor: avatarColor, nightWindow: nightWindow)
    }

    private static func dayNumber(_ date: String) -> Int? {
        guard let start = try? AppTimeZone.dayRange(date).start else { return nil }
        // Stockholm midnight is 1–2 hours off a UTC day boundary; rounding absorbs that and DST.
        return Int((start.timeIntervalSince1970 / 86_400).rounded())
    }
}
