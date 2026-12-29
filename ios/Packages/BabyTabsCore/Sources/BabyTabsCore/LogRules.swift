import Foundation

/// One of the diaper screen's seven tiles (PWA `lib/diapers.ts`): pee, poop or both in a size, or
/// empty without one.
public struct DiaperOption: Hashable, Sendable {
    public var type: DiaperType
    public var size: DiaperSize?

    public static let all = [
        DiaperOption(type: .pee, size: .small), DiaperOption(type: .pee, size: .large),
        DiaperOption(type: .poop, size: .small), DiaperOption(type: .poop, size: .large),
        DiaperOption(type: .both, size: .small), DiaperOption(type: .both, size: .large),
        DiaperOption(type: .empty, size: nil),
    ]

    public init(type: DiaperType, size: DiaperSize? = nil) {
        self.type = type
        self.size = size
    }
}

/// Maps a `DiaperOption` tile to the store's `(pee, poop, size, notes)` fields.
public struct DiaperRequest: Encodable, Equatable, Sendable {
    public var pee: Bool
    public var poop: Bool
    public var size: DiaperSize?
    public var notes: String?

    public init(option: DiaperOption, notes: String?) {
        pee = option.type == .pee || option.type == .both
        poop = option.type == .poop || option.type == .both
        size = option.type == .empty ? nil : option.size
        self.notes = notes
    }
}

public enum BottleRules {
    public static let presets = [30, 60, 90, 120]

    /// The custom field keeps ASCII digits only, at most four (≤ 9999 ml, spec D3): the backend's
    /// `int` would reject a longer number with a raw 400.
    public static func sanitize(_ text: String) -> String {
        String(text.filter { $0.isASCII && $0.isNumber }.prefix(4))
    }

    /// What Save would send: the custom amount while that field is open, else the preset; `nil`
    /// (Save disabled) unless it is a whole number above 0.
    public static func amount(preset: Int?, customOpen: Bool, customText: String) -> Int? {
        guard customOpen else { return preset }
        guard let amount = Int(customText), amount > 0 else { return nil }
        return amount
    }
}

/// What the Feed sheet can log.
public enum FeedType: String, CaseIterable, Sendable {
    case breast, bottle, solids
}

/// Which feed types an iPhone shows in the Feed sheet. Only the sheet follows it: what is logged stays.
public enum FeedTypeRules {
    /// At least one type stays on, so the Feed sheet is never empty.
    public static func canTurnOff(_ type: FeedType, shown: Set<FeedType>) -> Bool {
        !shown.subtracting([type]).isEmpty
    }

    /// The Feed sheet's groups, top to bottom. While a breastfeed runs its drawer offers only a bottle.
    public static func groups(shown: Set<FeedType>, breastfeedRuns: Bool) -> [FeedType] {
        FeedType.allCases.filter { shown.contains($0) && (!breastfeedRuns || $0 == .bottle) }
    }

    /// Time and Note belong to what a tap saves; a breastfeed alone has neither.
    public static func showsTimeAndNote(_ groups: [FeedType]) -> Bool {
        groups.contains { $0 != .breast }
    }
}

/// A bottle, diaper or solids feed happens at one instant, from the birth date to now.
public enum InstantRules {
    /// What the time picker offers. `time` (an edited event's own) widens it: an imported event from
    /// before the birth date shows its real time instead of the nearest allowed one.
    public static func pickable(birthDate: String, now: Date, including time: Date? = nil) -> ClosedRange<Date> {
        let birth = (try? AppTimeZone.dayRange(birthDate).start) ?? .distantPast
        let time = time ?? now
        return min(birth, now, time)...max(now, time)
    }
}

public enum NoteRules {
    /// The trimmed note; `nil` when blank.
    public static func trimmed(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

public enum WeightRules {
    /// ASCII digits only, at most five: the server's own range check (200–30000 g) answers
    /// anything larger, and the backend's `int` is never overflowed.
    public static func sanitize(_ text: String) -> String {
        String(text.filter { $0.isASCII && $0.isNumber }.prefix(5))
    }

    /// What Save would send; `nil` (Save disabled) unless a whole number above 0 (PWA `canSave`).
    public static func grams(_ text: String) -> Int? {
        guard let grams = Int(text), grams > 0 else { return nil }
        return grams
    }
}
