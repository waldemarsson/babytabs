import BabyTabsCore
import Foundation
import Observation

/// Local caregiver profile backed by `UserDefaults`, storing display name alongside UI language and
/// whether Today shows the nap prediction (SWF-59), Ultra-Dim Night Mode (SWF-68) and the reminders
/// (SWF-69): per iPhone, never synced.
@Observable
final class LocalProfileStore {
    static let nameStorageKey = "babytabs-caregiver-name"
    static let napPredictionStorageKey = "babytabs-nap-prediction"
    static let nightModeStorageKey = "babytabs-night-mode"
    static let nightModeScheduleStorageKey = "babytabs-night-mode-schedule"
    static let nightModeFromStorageKey = "babytabs-night-mode-from"
    static let nightModeToStorageKey = "babytabs-night-mode-to"
    static let reminderNapKey = "babytabs-reminder-nap"
    static let reminderNapLeadKey = "babytabs-reminder-nap-lead"
    static let reminderBedtimeKey = "babytabs-reminder-bedtime"
    static let reminderVitaminDKey = "babytabs-reminder-vitamind"
    static let reminderVitaminDMinuteKey = "babytabs-reminder-vitamind-minute"

    private(set) var name: String?
    private(set) var showsNapPrediction: Bool
    private(set) var nightMode: NightModeSettings
    private(set) var reminders: ReminderSettings
    /// A reminder setting or the nap prediction switch changed: reminders reschedule.
    @ObservationIgnored var onReminderInputsChange: () -> Void = {}
    let language: LanguageSetting
    @ObservationIgnored let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.language = LanguageSetting(defaults: defaults)
        self.name = Self.normalizedName(defaults.string(forKey: Self.nameStorageKey))
        self.showsNapPrediction = defaults.object(forKey: Self.napPredictionStorageKey) as? Bool ?? true
        self.nightMode = NightModeSettings(
            manual: defaults.bool(forKey: Self.nightModeStorageKey),
            scheduled: defaults.bool(forKey: Self.nightModeScheduleStorageKey),
            fromMinute: defaults.object(forKey: Self.nightModeFromStorageKey) as? Int ?? NightModeSettings.defaultFrom,
            toMinute: defaults.object(forKey: Self.nightModeToStorageKey) as? Int ?? NightModeSettings.defaultTo
        )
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

    func setNightMode(_ settings: NightModeSettings) {
        nightMode = settings
        defaults.set(settings.manual, forKey: Self.nightModeStorageKey)
        defaults.set(settings.scheduled, forKey: Self.nightModeScheduleStorageKey)
        defaults.set(settings.fromMinute, forKey: Self.nightModeFromStorageKey)
        defaults.set(settings.toMinute, forKey: Self.nightModeToStorageKey)
    }

    func setShowsNapPrediction(_ shows: Bool) {
        showsNapPrediction = shows
        defaults.set(shows, forKey: Self.napPredictionStorageKey)
        onReminderInputsChange()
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

    private static func normalizedName(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
