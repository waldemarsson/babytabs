import BabyTabsCore
import SwiftUI
import UIKit

/// Calm local reminders (SWF-69) on Settings home: per iPhone. Sleep reminders need Sleep and Nap times;
/// the vitamin D one needs Vitamin D. Options show only while the reminder is on (SWF-183).
struct RemindersSection: View {
    @Environment(\.palette) private var palette
    let session: AppSession

    var body: some View {
        let settings = session.profile.reminders
        let preferences = session.household?.preferences
        let refused = session.reminders?.isDenied == true
        let sleepOn = TodayRules.tracks(preferences, .sleep) && session.profile.showsNapPrediction
        let vitaminDOn = TodayRules.tracks(preferences, .vitaminD)
        let nap = ReminderRowState(chosen: settings.napHeadsUp, possible: sleepOn, refused: refused)
        let bedtime = ReminderRowState(chosen: settings.bedtime, possible: sleepOn, refused: refused)
        let vitaminD = ReminderRowState(chosen: settings.vitaminD, possible: vitaminDOn, refused: refused)
        Section("Reminders on this iPhone") {
            if refused { deniedRow }
            toggle(
                "Nap", nap, \.napHeadsUp, needs: "Needs Sleep and Nap times in What we track", id: "reminderNapToggle")
            if nap == .on {
                Picker("Remind me", selection: binding(\.napLeadMinutes)) {
                    ForEach(ReminderSettings.leadOptions, id: \.self) { Text("\($0) min before").tag($0) }
                }
                .pickerStyle(.menu)
                .tint(palette.textSecondary)
                .accessibilityIdentifier("reminderNapLeadPicker")
            }
            toggle(
                "Bedtime", bedtime, \.bedtime, needs: "Needs Sleep and Nap times in What we track",
                detail: bedtime == .on ? Text("\(30) min before") : nil, id: "reminderBedtimeToggle")
            toggle(
                "Vitamin D", vitaminD, \.vitaminD, needs: "Needs Vitamin D in What we track",
                id: "reminderVitaminDToggle")
            if vitaminD == .on {
                MinuteRow(title: "Time", minute: binding(\.vitaminDMinute))
                    .accessibilityIdentifier("reminderVitaminDTime")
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
        _ title: LocalizedStringKey, _ state: ReminderRowState, _ key: WritableKeyPath<ReminderSettings, Bool>,
        needs: LocalizedStringKey, detail: Text? = nil, id: String
    ) -> some View {
        Toggle(isOn: Binding(get: { state == .on }, set: { binding(key).wrappedValue = $0 })) {
            SettingLabel(title: Text(title), detail: state == .unavailable ? Text(needs) : detail)
        }
        .disabled(state == .unavailable)
        .accessibilityIdentifier(id)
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
