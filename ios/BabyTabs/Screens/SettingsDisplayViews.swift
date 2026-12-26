import BabyTabsCore
import SwiftUI

/// Settings › Night mode (SWF-68, SWF-183): one choice, its hours when it has any, and how it looks. At
/// night follows the selected baby's night window unless this iPhone sets its own times (SWF-114).
struct NightModeView: View {
    @Environment(\.palette) private var palette
    let profile: LocalProfileStore
    let baby: Baby?
    let format: TodayFormat

    var body: some View {
        let settings = profile.nightMode
        GroupedList {
            Section {
                ForEach(NightModeSettings.Mode.allCases, id: \.self) { mode in
                    ChoiceRow(title: format.nightModeName(mode), isSelected: settings.mode == mode) {
                        update { $0.mode = mode }
                    }
                    .accessibilityIdentifier("nightMode-\(mode)")
                }
            } footer: {
                if settings.mode != .atNight { explanation }
            }
            if settings.mode == .atNight {
                Section {
                    Toggle(
                        isOn: Binding(
                            get: { !settings.usesCustomSchedule },
                            set: { follows in update { $0.usesCustomSchedule = !follows } })
                    ) {
                        SettingLabel(
                            title: Text("Same as \(baby?.name ?? "")'s night"),
                            detail: settings.usesCustomSchedule
                                ? nil : Text(verbatim: format.nightHours(baby?.nightWindow ?? .default)))
                    }
                    .accessibilityIdentifier("nightModeFollowsBaby")
                    if settings.usesCustomSchedule {
                        MinuteRow(title: "From", minute: time(\.fromMinute)).accessibilityIdentifier("nightModeFrom")
                        MinuteRow(title: "To", minute: time(\.toMinute)).accessibilityIdentifier("nightModeTo")
                    }
                } header: {
                    Text("Hours")
                } footer: {
                    explanation
                }
            }
            Section("How it looks") { example }
        }
        .paletteNavigationTitle(Text("Night mode"))
    }

    private var explanation: some View {
        Text("Black screen and amber text in the whole app. This iPhone only.")
    }

    /// Always in night mode's own colors, and only a picture: it opens nothing.
    private var example: some View {
        let card = format.nightModeExample()
        return SleepCard(
            columns: card.columns, track: card.track, stats: card.stats, asleep: true, action: .none, format: format
        ) {}
        .environment(\.palette, .ultraDim)
        .allowsHitTesting(false)
        .padding(14)
        .background(Palette.ultraDim.bg, in: .rect(cornerRadius: Theme.Radius.card))
        .overlay {
            // On the black screen itself the picture would have no edge.
            if palette.isDim {
                RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(palette.divider)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            Text(verbatim: card.columns.map { "\($0.label) \($0.value), \($0.detail)" }.joined(separator: ". "))
        )
        .accessibilityIdentifier("nightModeExample")
        .clearRow(edgeToEdge: true)
    }

    private func time(_ key: WritableKeyPath<NightModeSettings, Int>) -> Binding<Int> {
        Binding(get: { profile.nightMode[keyPath: key] }, set: { minute in update { $0[keyPath: key] = minute } })
    }

    private func update(_ change: (inout NightModeSettings) -> Void) {
        var settings = profile.nightMode
        change(&settings)
        profile.setNightMode(settings)
    }
}

/// Settings › Time zone (SWF-71): which zone days and clock times use on this iPhone.
struct TimeZoneView: View {
    let profile: LocalProfileStore
    let format: TodayFormat

    var body: some View {
        GroupedList {
            Section {
                ForEach([false, true], id: \.self) { follows in
                    ChoiceRow(
                        title: format.timeZoneChoice(followsDevice: follows),
                        isSelected: profile.followsDeviceTimeZone == follows
                    ) {
                        // Each change reloads the app's days and reminders.
                        if profile.followsDeviceTimeZone != follows { profile.setFollowsDeviceTimeZone(follows) }
                    }
                    .accessibilityIdentifier(follows ? "timeZone-iPhone" : "timeZone-Stockholm")
                }
            } footer: {
                Text(
                    verbatim: format.timeZoneFooter(followsDevice: profile.followsDeviceTimeZone, device: .current)
                )
                .accessibilityIdentifier("timeZoneFooter")
            }
        }
        .paletteNavigationTitle(Text("Time zone"))
    }
}

/// One of several choices, the current one with a check mark.
private struct ChoiceRow: View {
    let title: String
    let isSelected: Bool
    let select: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: select) {
            HStack {
                Text(verbatim: title).foregroundStyle(palette.textPrimary)
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(Theme.Fonts.button)
                        .foregroundStyle(palette.sage)
                        .accessibilityHidden(true)
                }
            }
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A clock time saved as minutes after midnight, in the app's zone.
struct MinuteRow: View {
    let title: LocalizedStringKey
    @Binding var minute: Int

    var body: some View {
        // Read fresh, so a changed time zone applies without a relaunch.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = AppTimeZone.current
        let today = AppClock.now()
        return DatePicker(
            title,
            selection: Binding(
                get: {
                    calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: today) ?? today
                },
                set: {
                    let time = calendar.dateComponents([.hour, .minute], from: $0)
                    minute = (time.hour ?? 0) * 60 + (time.minute ?? 0)
                }),
            displayedComponents: .hourAndMinute
        )
        .appTimePicker()
    }
}
