import BabyTabsCore
import Foundation
import Observation

/// Local caregiver profile backed by `UserDefaults`, storing display name alongside UI language and
/// whether Today shows the nap prediction (SWF-59), the Feed sheet's types (SWF-220), Ultra-Dim Night Mode (SWF-68) and the reminders
/// (SWF-69), each baby's Sleep plan nap count and target bedtime (SWF-72) and dismissed development note (SWF-189),
/// the sleep sound player (SWF-74) and the baby monitor's sensitivity (SWF-155): per iPhone, never synced.
@Observable
final class LocalProfileStore {
    static let nameStorageKey = "babytabs-caregiver-name"
    static let napPredictionStorageKey = "babytabs-nap-prediction"
    static func feedTypeKey(_ type: FeedType) -> String { "babytabs-feed-\(type.rawValue)" }
    static let nightModeStorageKey = "babytabs-night-mode"
    static let nightModeScheduleStorageKey = "babytabs-night-mode-schedule"
    static let nightModeFromStorageKey = "babytabs-night-mode-from"
    static let nightModeToStorageKey = "babytabs-night-mode-to"
    static let nightModeCustomStorageKey = "babytabs-night-mode-custom"
    static let reminderNapKey = "babytabs-reminder-nap"
    static let reminderNapLeadKey = "babytabs-reminder-nap-lead"
    static let reminderBedtimeKey = "babytabs-reminder-bedtime"
    static let reminderVitaminDKey = "babytabs-reminder-vitamind"
    static let reminderVitaminDMinuteKey = "babytabs-reminder-vitamind-minute"
    static let followDeviceTimeZoneKey = "babytabs-follow-device-timezone"
    static let noiseTypeKey = "babytabs-noise-type"
    static let noiseTimerKey = "babytabs-noise-timer"
    static let noiseVolumeKey = "babytabs-noise-volume"
    static let noiseStopWithSleepKey = "babytabs-noise-stop-with-sleep"
    static let noiseKeys = [noiseTypeKey, noiseTimerKey, noiseVolumeKey, noiseStopWithSleepKey]
    static let monitorSensitivityKey = "babytabs-monitor-sensitivity"
    static let monitorParentIdKey = "babytabs-monitor-parent-id"

    private(set) var name: String?
    private(set) var showsNapPrediction: Bool
    /// Never empty.
    private(set) var shownFeedTypes: Set<FeedType>
    private(set) var nightMode: NightModeSettings
    private(set) var reminders: ReminderSettings
    /// Time zone "Same as iPhone" (SWF-71): days and clock times in this iPhone's zone, not Stockholm.
    private(set) var followsDeviceTimeZone: Bool
    /// The sleep sound player's last sound, timer, volume and stop-with-sleep switch (SWF-74).
    private(set) var noise: NoiseSettings
    /// How loud the nursery must get, as last chosen on this parent iPhone (SWF-155).
    private(set) var monitorSensitivity: MonitorSensitivity
    /// Random, and the same for good, so a baby station knows this iPhone when it reconnects.
    @ObservationIgnored let monitorParentId: UUID
    /// The time-zone switch changed: the app zone, Today and reminders follow.
    @ObservationIgnored var onTimeZoneChange: () -> Void = {}
    /// A reminder setting or the nap prediction switch changed: reminders reschedule.
    @ObservationIgnored var onReminderInputsChange: () -> Void = {}
    let language: LanguageSetting
    @ObservationIgnored let defaults: UserDefaults

    init(defaults: UserDefaults = .standard, preferredLanguages: [String] = Locale.preferredLanguages) {
        self.defaults = defaults
        self.language = LanguageSetting(defaults: defaults, preferredLanguages: preferredLanguages)
        self.name = Self.savedName(in: defaults)
        self.showsNapPrediction = defaults.object(forKey: Self.napPredictionStorageKey) as? Bool ?? true
        let shown = FeedType.allCases.filter { defaults.object(forKey: Self.feedTypeKey($0)) as? Bool ?? true }
        self.shownFeedTypes = Set(shown.isEmpty ? FeedType.allCases : shown)
        self.followsDeviceTimeZone = defaults.bool(forKey: Self.followDeviceTimeZoneKey)
        let from = defaults.object(forKey: Self.nightModeFromStorageKey) as? Int
        let to = defaults.object(forKey: Self.nightModeToStorageKey) as? Int
        self.nightMode = NightModeSettings(
            manual: defaults.bool(forKey: Self.nightModeStorageKey),
            scheduled: defaults.bool(forKey: Self.nightModeScheduleStorageKey),
            // Before SWF-114 there was no switch: times someone chose stay theirs (Q3).
            usesCustomSchedule: defaults.object(forKey: Self.nightModeCustomStorageKey) as? Bool
                ?? NightModeSettings.savedTimesAreCustom(fromMinute: from, toMinute: to),
            fromMinute: from ?? NightModeSettings.defaultFrom,
            toMinute: to ?? NightModeSettings.defaultTo
        )
        self.noise = NoiseSettings(
            storedType: defaults.string(forKey: Self.noiseTypeKey),
            timerMinutes: defaults.object(forKey: Self.noiseTimerKey) as? Int,
            volume: defaults.object(forKey: Self.noiseVolumeKey) as? Double,
            stopWithSleep: defaults.object(forKey: Self.noiseStopWithSleepKey) as? Bool)
        self.monitorSensitivity =
            (defaults.object(forKey: Self.monitorSensitivityKey) as? Int).flatMap(UInt8.init(exactly:))
            .flatMap(MonitorSensitivity.init(rawValue:)) ?? .medium
        let parentId = defaults.string(forKey: Self.monitorParentIdKey).flatMap(UUID.init(uuidString:)) ?? UUID()
        defaults.set(parentId.uuidString, forKey: Self.monitorParentIdKey)
        self.monitorParentId = parentId
        let lead = defaults.object(forKey: Self.reminderNapLeadKey) as? Int
        self.reminders = ReminderSettings(
            napHeadsUp: defaults.bool(forKey: Self.reminderNapKey),
            napLeadMinutes: lead.flatMap { ReminderSettings.leadOptions.contains($0) ? $0 : nil }
                ?? ReminderSettings.defaultLead,
            bedtime: defaults.bool(forKey: Self.reminderBedtimeKey),
            vitaminD: defaults.bool(forKey: Self.reminderVitaminDKey),
            vitaminDMinute: defaults.object(forKey: Self.reminderVitaminDMinuteKey) as? Int
                ?? ReminderSettings.defaultVitaminDMinute
        )
    }

    func setReminders(_ settings: ReminderSettings) {
        reminders = settings
        defaults.set(settings.napHeadsUp, forKey: Self.reminderNapKey)
        defaults.set(settings.napLeadMinutes, forKey: Self.reminderNapLeadKey)
        defaults.set(settings.bedtime, forKey: Self.reminderBedtimeKey)
        defaults.set(settings.vitaminD, forKey: Self.reminderVitaminDKey)
        defaults.set(settings.vitaminDMinute, forKey: Self.reminderVitaminDMinuteKey)
        onReminderInputsChange()
    }

    func setNoise(_ settings: NoiseSettings) {
        noise = settings
        defaults.set(settings.type.rawValue, forKey: Self.noiseTypeKey)
        defaults.set(settings.timer.rawValue, forKey: Self.noiseTimerKey)
        defaults.set(settings.volume, forKey: Self.noiseVolumeKey)
        defaults.set(settings.stopWithSleep, forKey: Self.noiseStopWithSleepKey)
    }

    func setMonitorSensitivity(_ sensitivity: MonitorSensitivity) {
        monitorSensitivity = sensitivity
        defaults.set(Int(sensitivity.rawValue), forKey: Self.monitorSensitivityKey)
    }

    func setNightMode(_ settings: NightModeSettings) {
        nightMode = settings
        defaults.set(settings.manual, forKey: Self.nightModeStorageKey)
        defaults.set(settings.scheduled, forKey: Self.nightModeScheduleStorageKey)
        defaults.set(settings.usesCustomSchedule, forKey: Self.nightModeCustomStorageKey)
        defaults.set(settings.fromMinute, forKey: Self.nightModeFromStorageKey)
        defaults.set(settings.toMinute, forKey: Self.nightModeToStorageKey)
    }

    func setFollowsDeviceTimeZone(_ follows: Bool) {
        followsDeviceTimeZone = follows
        defaults.set(follows, forKey: Self.followDeviceTimeZoneKey)
        onTimeZoneChange()
    }

    func setShowsNapPrediction(_ shows: Bool) {
        showsNapPrediction = shows
        defaults.set(shows, forKey: Self.napPredictionStorageKey)
        onReminderInputsChange()
    }

    /// Turning off the last one does nothing.
    func setShowsFeedType(_ type: FeedType, _ shows: Bool) {
        guard shows || FeedTypeRules.canTurnOff(type, shown: shownFeedTypes) else { return }
        if shows { shownFeedTypes.insert(type) } else { shownFeedTypes.remove(type) }
        defaults.set(shows, forKey: Self.feedTypeKey(type))
    }

    func setName(_ raw: String?) {
        let normalized = Self.normalizedName(raw)
        name = normalized
        if let normalized {
            defaults.set(normalized, forKey: Self.nameStorageKey)
        } else {
            defaults.removeObject(forKey: Self.nameStorageKey)
        }
    }

    static func planNapsKey(_ babyId: UUID) -> String { "babytabs-plan-naps-\(babyId.uuidString)" }
    static func planBedtimeKey(_ babyId: UUID) -> String { "babytabs-plan-bedtime-\(babyId.uuidString)" }

    /// The baby's preferred nap count and target bedtime on this iPhone (SWF-72); anything absent,
    /// out of range for the baby's `nightWindow` or not a number reads as Auto.
    func planOverrides(for babyId: UUID, nightWindow: NightWindow) -> SleepPlanOverrides {
        let naps = defaults.object(forKey: Self.planNapsKey(babyId)) as? Int
        let bedtime = defaults.object(forKey: Self.planBedtimeKey(babyId)) as? Int
        return SleepPlanOverrides(
            napCount: naps.flatMap { SleepPlanOverrides.napCounts.contains($0) ? $0 : nil },
            bedtimeMinute: bedtime.flatMap {
                SleepPlanOverrides.bedtimeRange(for: nightWindow).contains($0)
                    && $0 % SleepPlanOverrides.bedtimeStep == 0 ? $0 : nil
            })
    }

    /// Stores the baby's plan preference on this iPhone; Auto removes the key. Reminders follow it.
    func setPlanOverrides(_ overrides: SleepPlanOverrides, for babyId: UUID) {
        for (key, value) in [
            (Self.planNapsKey(babyId), overrides.napCount), (Self.planBedtimeKey(babyId), overrides.bedtimeMinute),
        ] {
            if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
        }
        onReminderInputsChange()
    }

    static func developmentDismissedKey(_ babyId: UUID) -> String {
        "babytabs-development-dismissed-\(babyId.uuidString)"
    }

    /// The baby's dismissed development note on this iPhone (SWF-189); nil when none was, or it can't be read.
    func developmentDismissal(for babyId: UUID) -> DevelopmentDismissal? {
        guard let stored = defaults.dictionary(forKey: Self.developmentDismissedKey(babyId)),
            let leaps = stored["leaps"] as? [Int]
        else { return nil }
        return DevelopmentDismissal(noteKey: stored["note"] as? String, leaps: Set(leaps))
    }

    func setDevelopmentDismissal(_ dismissal: DevelopmentDismissal, for babyId: UUID) {
        var stored: [String: Any] = ["leaps": dismissal.leaps.sorted()]
        stored["note"] = dismissal.noteKey
        defaults.set(stored, forKey: Self.developmentDismissedKey(babyId))
    }

    /// The caregiver's name, once onboarding saved one.
    static func savedName(in defaults: UserDefaults) -> String? {
        normalizedName(defaults.string(forKey: nameStorageKey))
    }

    private static func normalizedName(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
