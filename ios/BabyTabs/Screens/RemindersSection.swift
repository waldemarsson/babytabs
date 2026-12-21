import BabyTabsCore
import SwiftUI
import UIKit

/// Calm local reminders (SWF-69) on Settings home, next to Night Mode: per iPhone. Sleep reminders
/// need Sleep tracking and the nap prediction; the vitamin D one needs vitamin D tracking.
struct RemindersSection: View {
    @Environment(\.palette) private var palette
    let session: AppSession

    /// Gregorian in the app's zone (Stockholm, or the device's with "Follow device timezone"), read
    /// fresh so a switch applies without relaunch.
    private static var appCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = AppTimeZone.current
        return calendar
    }

    var body: some View {
        let settings = session.profile.reminders
        let preferences = session.household?.preferences
        let sleepOn = TodayRules.tracks(preferences, .sleep) && session.profile.showsNapPrediction
        let vitaminDOn = TodayRules.tracks(preferences, .vitaminD)
        Section {
            if session.reminders?.isDenied == true { deniedRow }
            toggle(
                "Nap heads-up", symbol: "moon.zzz", tint: palette.tint(.sleep), \.napHeadsUp, id: "reminderNapToggle"
            )
            .disabled(!sleepOn)
            HStack {
                Text("Before the nap window")
                    .font(Theme.Fonts.meta)
                    .foregroundStyle(palette.textSecondary)
                Spacer()
                Picker(selection: binding(\.napLeadMinutes)) {
                    ForEach(ReminderSettings.leadOptions, id: \.self) { Text("\($0) min").tag($0) }
                } label: {
                    Text("Before the nap window")
                }
                .pickerStyle(.segmented)
                .frame(width: 190)
                .accessibilityIdentifier("reminderNapLeadPicker")
            }
            .disabled(!sleepOn || !settings.napHeadsUp)
            toggle(
                "Bedtime wind-down", symbol: "bed.double", tint: palette.sleepNight, \.bedtime,
                detail: "30 min before the bedtime window", id: "reminderBedtimeToggle"
            )
            .disabled(!sleepOn)
            toggle(
                "Vitamin D reminder", symbol: "sun.max", tint: palette.tint(.vitaminD), \.vitaminD,
                id: "reminderVitaminDToggle"
            )
            .disabled(!vitaminDOn)
            timeRow.disabled(!vitaminDOn || !settings.vitaminD)
        } header: {
            Text("Reminders")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("Gentle, local notifications from this iPhone.")
                if !sleepOn {
                    Text("Turn on Sleep tracking and Nap prediction to use sleep reminders.")
                        .accessibilityIdentifier("remindersSleepGated")
                }
                if !vitaminDOn { Text("Turn vitamin D tracking on to use the reminder.") }
            }
        }
        // Allowed or refused in iOS Settings meanwhile.
        .task { await session.reminders?.updateAuthorization() }
    }

    private var deniedRow: some View {
        HStack {
            Text("Notifications are off for BabyTabs.")
                .font(Theme.Fonts.meta)
                .foregroundStyle(palette.textSecondary)
            Spacer()
            Button("Open Settings") {
                guard let url = URL(string: UIApplication.openNotificationSettingsURLString) else { return }
                UIApplication.shared.open(url)
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("remindersOpenSettings")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("remindersDeniedRow")
    }

    private func toggle(
        _ title: LocalizedStringKey, symbol: String, tint: Color, _ key: WritableKeyPath<ReminderSettings, Bool>,
        detail: LocalizedStringKey? = nil, id: String
    ) -> some View {
        Toggle(isOn: binding(key)) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 28, height: 28)
                    .background(tint.opacity(0.16), in: .rect(cornerRadius: 7))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                    if let detail {
                        Text(detail)
                            .font(Theme.Fonts.meta)
                            .foregroundStyle(palette.textSecondary)
                    }
                }
            }
        }
        .tint(palette.sage)
        .accessibilityIdentifier(id)
    }

    private var timeRow: some View {
        let calendar = Self.appCalendar
        let today = AppClock.now()
        return DatePicker(
            selection: Binding(
                get: {
                    let minute = session.profile.reminders.vitaminDMinute
                    return calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: today) ?? today
                },
                set: {
                    let time = calendar.dateComponents([.hour, .minute], from: $0)
                    var settings = session.profile.reminders
                    settings.vitaminDMinute = (time.hour ?? 0) * 60 + (time.minute ?? 0)
                    Task { await session.updateReminders(settings) }
                }),
            displayedComponents: .hourAndMinute
        ) {
            Text("Time")
                .font(Theme.Fonts.meta)
                .foregroundStyle(palette.textSecondary)
        }
        .environment(\.timeZone, AppTimeZone.current)
        .environment(\.locale, Locale(identifier: session.profile.language.code == "sv" ? "sv_SE" : "en_GB"))
        .accessibilityIdentifier("reminderVitaminDTime")
    }

    private func binding<Value>(_ key: WritableKeyPath<ReminderSettings, Value>) -> Binding<Value> {
        Binding(
            get: { session.profile.reminders[keyPath: key] },
            set: {
                var settings = session.profile.reminders
                settings[keyPath: key] = $0
                Task { await session.updateReminders(settings) }
            })
    }
}
