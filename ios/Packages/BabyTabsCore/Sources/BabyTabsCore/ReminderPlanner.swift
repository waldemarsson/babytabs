import Foundation

/// This iPhone's reminder choices (SWF-69), stored per device and never synced. All off by default:
/// reminders are opt-in.
public struct ReminderSettings: Sendable, Equatable {
    public static let leadOptions = [15, 20, 30]
    public static let defaultLead = 20
    /// 09:00 Stockholm.
    public static let defaultVitaminDMinute = 9 * 60

    public var napHeadsUp: Bool
    public var napLeadMinutes: Int
    public var bedtime: Bool
    public var vitaminD: Bool
    /// Minute of the Stockholm day.
    public var vitaminDMinute: Int

    public init(
        napHeadsUp: Bool = false, napLeadMinutes: Int = defaultLead, bedtime: Bool = false, vitaminD: Bool = false,
        vitaminDMinute: Int = defaultVitaminDMinute
    ) {
        self.napHeadsUp = napHeadsUp
        self.napLeadMinutes = napLeadMinutes
        self.bedtime = bedtime
        self.vitaminD = vitaminD
        self.vitaminDMinute = vitaminDMinute
    }

    public var anyOn: Bool { napHeadsUp || bedtime || vitaminD }
}

/// How a reminder reads in Settings (SWF-183): its options show only while it is `on`.
public enum ReminderRowState: Sendable {
    case off, on
    /// What it reminds about isn't tracked: the switch is disabled, off, and says what to turn on.
    case unavailable

    /// The saved choice comes back once the reminder is `possible` and notifications aren't `refused`.
    public init(chosen: Bool, possible: Bool, refused: Bool) {
        self = !possible ? .unavailable : chosen && !refused ? .on : .off
    }
}

public enum ReminderKind: String, Sendable, CaseIterable {
    case nap, bedtime
    case vitaminD = "vitamind"

    public var isSleep: Bool { self != .vitaminD }
}

/// One baby as the planner sees it: the same sleep log and prediction Today uses, and whether
/// today's vitamin D dose exists (logged here or synced).
public struct ReminderBaby: Sendable {
    public let id: UUID
    public let name: String
    public let sleeps: [SleepInterval]
    public let prediction: SleepPrediction?
    public let vitaminDLoggedToday: Bool

    public init(
        id: UUID, name: String, sleeps: [SleepInterval], prediction: SleepPrediction?, vitaminDLoggedToday: Bool
    ) {
        self.id = id
        self.name = name
        self.sleeps = sleeps
        self.prediction = prediction
        self.vitaminDLoggedToday = vitaminDLoggedToday
    }

    public var sleepRunning: Bool { sleeps.contains { $0.end == nil } }
}

/// A local notification the app wants pending.
public struct PlannedReminder: Sendable, Equatable {
    public let id: String
    public let kind: ReminderKind
    public let babyId: UUID
    public let babyName: String
    public let fireDate: Date
    /// The predicted window the copy names; `nil` for vitamin D.
    public let window: PredictedTimeWindow?
    /// More than one baby in the household: the bedtime copy names the baby.
    public let multipleBabies: Bool

    public init(
        id: String, kind: ReminderKind, babyId: UUID, babyName: String, fireDate: Date, window: PredictedTimeWindow?,
        multipleBabies: Bool
    ) {
        self.id = id
        self.kind = kind
        self.babyId = babyId
        self.babyName = babyName
        self.fireDate = fireDate
        self.window = window
        self.multipleBabies = multipleBabies
    }
}

/// What was last scheduled for a nap or bedtime id, so a reminder that already fired for this awake
/// period (or bedtime day) isn't sent again when the prediction moves.
public struct ReminderLedgerEntry: Codable, Sendable, Equatable {
    public let key: String
    public let fireDate: Date

    public init(key: String, fireDate: Date) {
        self.key = key
        self.fireDate = fireDate
    }
}

public struct ReminderPlan: Sendable, Equatable {
    /// Nearest first: nap and bedtime, then vitamin D days in date order; at most `maxPending`.
    public var requests: [PlannedReminder]
    public var ledger: [String: ReminderLedgerEntry]
}

/// Decides which calm local reminders should exist (SWF-69). Never late, never repeating: a fire
/// time that has passed schedules nothing, and each nap heads-up or wind-down fires at most once.
public enum ReminderPlanner {
    /// iOS keeps at most 64 pending local notifications per app.
    public static let maxPending = 64
    public static let bedtimeLeadMinutes = 30
    public static let vitaminDDays = 7
    public static let snoozeMinutes = 15

    public static func plan(
        settings: ReminderSettings, preferences: HouseholdPreferences?, showsNapPrediction: Bool,
        babies: [ReminderBaby], ledger: [String: ReminderLedgerEntry], now: Date, reservedSlots: Int = 0,
        zone: TimeZone = AppTimeZone.current
    ) -> ReminderPlan {
        let ids = Set(babies.map(\.id))
        var ledger = ledger.filter { ReminderPlanner.parse($0.key).map { ids.contains($0.babyId) } ?? false }
        let multiple = babies.count > 1
        let sleepOn = TodayRules.tracks(preferences, .sleep) && showsNapPrediction
        var sleepRequests: [PlannedReminder] = []
        var doseRequests: [PlannedReminder] = []

        for baby in babies {
            func request(_ kind: ReminderKind, _ fire: Date, window: PredictedTimeWindow?, date: String? = nil)
                -> PlannedReminder
            {
                PlannedReminder(
                    id: id(kind, babyId: baby.id, date: date), kind: kind, babyId: baby.id, babyName: baby.name,
                    fireDate: fire, window: window, multipleBabies: multiple)
            }
            /// Once per `key`: a ledger entry for the same key whose time passed has already fired.
            func once(_ kind: ReminderKind, key: String, window: PredictedTimeWindow, leadMinutes: Int) {
                let reminderId = id(kind, babyId: baby.id)
                if let entry = ledger[reminderId], entry.key == key, entry.fireDate <= now { return }
                let fire = window.windowStart.addingTimeInterval(-Double(leadMinutes) * 60)
                guard fire > now else { return }
                ledger[reminderId] = ReminderLedgerEntry(key: key, fireDate: fire)
                sleepRequests.append(request(kind, fire, window: window))
            }

            if sleepOn, !baby.sleepRunning, let prediction = baby.prediction, prediction.state == .awake {
                if settings.napHeadsUp, let nap = prediction.nextNap {
                    // The awake period: when the last sleep ended.
                    let wake = baby.sleeps.compactMap(\.end).max().map { "\($0.timeIntervalSince1970)" } ?? "none"
                    let window = PredictedTimeWindow(
                        windowStart: nap.windowStart, pointEstimate: nap.pointEstimate, windowEnd: nap.windowEnd)
                    once(.nap, key: wake, window: window, leadMinutes: settings.napLeadMinutes)
                }
                if settings.bedtime, let bedtime = prediction.projectedBedtime {
                    once(
                        .bedtime, key: AppTimeZone.appDateString(at: bedtime.windowStart, in: zone), window: bedtime,
                        leadMinutes: bedtimeLeadMinutes)
                }
            }

            if settings.vitaminD, TodayRules.tracks(preferences, .vitaminD) {
                let today = AppTimeZone.appDateString(at: now, in: zone)
                for offset in 0..<vitaminDDays {
                    guard let date = try? AppTimeZone.addDays(offset, to: today),
                        let fire = wallTime(date: date, minute: settings.vitaminDMinute, zone: zone), fire > now,
                        !(offset == 0 && baby.vitaminDLoggedToday)
                    else { continue }
                    doseRequests.append(request(.vitaminD, fire, window: nil, date: date))
                }
            }
        }

        let ordered =
            sleepRequests.sorted { $0.fireDate < $1.fireDate } + doseRequests.sorted { $0.fireDate < $1.fireDate }
        return ReminderPlan(requests: Array(ordered.prefix(max(0, maxPending - reservedSlots))), ledger: ledger)
    }

    /// A delivered or snoozed reminder that no longer applies: its baby is gone, its sleep started,
    /// or today's dose was logged.
    public static func isMoot(
        _ id: String, babies: [ReminderBaby], now: Date, zone: TimeZone = AppTimeZone.current
    ) -> Bool {
        guard let parsed = parse(id) else { return false }
        guard let baby = babies.first(where: { $0.id == parsed.babyId }) else { return true }
        if parsed.kind.isSleep { return baby.sleepRunning }
        let today = AppTimeZone.appDateString(at: now, in: zone)
        return baby.vitaminDLoggedToday && (parsed.snooze || parsed.date == today)
    }

    /// Wall-clock `minute` of `date` in `zone`, so 09:00 stays 09:00 across DST.
    private static func wallTime(date: String, minute: Int, zone: TimeZone) -> Date? {
        guard let start = try? AppTimeZone.dayRange(date, in: zone).start else { return nil }
        return AppTimeZone.calendar(in: zone).date(
            bySettingHour: minute / 60, minute: minute % 60, second: 0, of: start)
    }

    // MARK: Ids

    /// `nap.<babyId>`, `bedtime.<babyId>`, `vitamind.<babyId>.<yyyy-MM-dd>`.
    public static func id(_ kind: ReminderKind, babyId: UUID, date: String? = nil) -> String {
        ([kind.rawValue, babyId.uuidString] + (date.map { [$0] } ?? [])).joined(separator: ".")
    }

    public static func snoozeId(_ kind: ReminderKind, babyId: UUID) -> String {
        "snooze.\(kind.rawValue).\(babyId.uuidString)"
    }

    public struct ParsedId: Sendable, Equatable {
        public let kind: ReminderKind
        public let babyId: UUID
        public let date: String?
        public let snooze: Bool
    }

    /// `nil` for anything that isn't a BabyTabs reminder id.
    public static func parse(_ id: String) -> ParsedId? {
        var parts = id.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        let snooze = parts.first == "snooze"
        if snooze { parts.removeFirst() }
        guard parts.count >= 2, let kind = ReminderKind(rawValue: parts[0]), let babyId = UUID(uuidString: parts[1])
        else { return nil }
        let date = parts.count > 2 ? parts[2] : nil
        guard parts.count == (kind == .vitaminD && !snooze ? 3 : 2) else { return nil }
        return ParsedId(kind: kind, babyId: babyId, date: date, snooze: snooze)
    }
}
