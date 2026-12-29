import BabyTabsCore
import SwiftUI

/// Settings › What we track. A choice that depends on another shows only while that one is on, and is
/// remembered meanwhile (SWF-183). Edits are optimistic and the household's switches are disabled while a
/// save is in flight, so a tap can't race the one before it.
struct SettingsTrackingView: View {
    @Environment(\.palette) private var palette
    let store: SettingsStore

    var body: some View {
        GroupedList {
            if let preferences = store.household?.preferences {
                cards(preferences)
            } else if let error = store.loadError {
                ErrorText(error: error).clearRow()
            } else {
                ProgressView().tint(palette.sage).frame(maxWidth: .infinity).padding(.top, 40).clearRow()
            }
        }
        .paletteNavigationTitle(Text("What we track"))
        .onAppear { Task { await store.load() } }
        .onChange(of: store.session.syncGeneration) { Task { await store.load() } }
    }

    @ViewBuilder
    private func cards(_ preferences: HouseholdPreferences) -> some View {
        Section {
            toggle(preferences, "Sleep", \.trackSleep, id: "trackSleepToggle")
            if preferences.trackSleep { napTimesToggle }
        }
        Section {
            toggle(preferences, "Feed (Settings)", \.trackFeed, id: "trackFeedToggle")
            if preferences.trackFeed {
                feedTypeToggle(.breast, "Breastfeeding (Charts)")
                feedTypeToggle(.bottle, "Bottle")
                feedTypeToggle(.solids, "Solids")
            }
        }
        Section { toggle(preferences, "Diaper", \.trackDiaper, id: "trackDiaperToggle") }
        Section {
            toggle(preferences, "Vitamin D", \.trackVitaminD, id: "trackVitaminDToggle")
            if preferences.trackVitaminD {
                toggle(preferences, "Highlight a late dose", \.vitaminDWarningEnabled, id: "vitaminDWarningToggle")
                if preferences.vitaminDWarningEnabled {
                    Picker("From", selection: binding(preferences, \.vitaminDWarningHour)) {
                        ForEach(0..<24, id: \.self) { hour in
                            Text(verbatim: TodayFormat.clockMinute(hour * 60)).tag(hour)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(palette.textSecondary)
                    .disabled(store.savingPreferences)
                    .accessibilityIdentifier("vitaminDWarningHourPicker")
                }
            }
        }
        Section {
            toggle(
                preferences,
                "Development", \.trackDevelopment, detail: "The weekly note on Today", id: "trackDevelopmentToggle")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if store.preferencesFailed {
                    Text("Could not save. Please try again.")
                        .foregroundStyle(palette.danger)
                        .accessibilityIdentifier("preferencesError")
                }
                Text("Turning something off hides it. What you have logged stays.")
                if !preferences.trackSleep, !preferences.trackFeed, !preferences.trackDiaper, !preferences.trackVitaminD
                {
                    Text("Nothing is tracked — your home screen will just show the timeline.")
                        .accessibilityIdentifier("nothingTracked")
                }
            }
        }
    }

    /// Per iPhone, so it saves at once rather than through the household's preferences (SWF-59 B).
    private var napTimesToggle: some View {
        let profile = store.session.profile
        return Toggle(isOn: Binding(get: { profile.showsNapPrediction }, set: { profile.setShowsNapPrediction($0) })) {
            SettingLabel(
                title: Text("Nap times"),
                detail: Text("When the next nap and bedtime are likely. This iPhone only"))
        }
        .accessibilityIdentifier("napPredictionToggle")
    }

    /// Per iPhone, like Nap times. The last one that is on can't be turned off, and says so.
    private func feedTypeToggle(_ type: FeedType, _ title: LocalizedStringKey) -> some View {
        let profile = store.session.profile
        let shows = profile.shownFeedTypes.contains(type)
        let isLast = shows && !FeedTypeRules.canTurnOff(type, shown: profile.shownFeedTypes)
        return Toggle(isOn: Binding(get: { shows }, set: { profile.setShowsFeedType(type, $0) })) {
            SettingLabel(title: Text(title), detail: Text(isLast ? "At least one stays on" : "This iPhone only"))
        }
        .disabled(isLast)
        .accessibilityIdentifier("feedTypeToggle-\(type.rawValue)")
    }

    private func toggle(
        _ preferences: HouseholdPreferences, _ title: LocalizedStringKey,
        _ keyPath: WritableKeyPath<HouseholdPreferences, Bool>,
        detail: LocalizedStringKey? = nil, id: String
    ) -> some View {
        Toggle(isOn: binding(preferences, keyPath)) {
            SettingLabel(title: Text(title), detail: detail.map { Text($0) })
        }
        .disabled(store.savingPreferences)
        .accessibilityIdentifier(id)
    }

    private func binding<Value>(
        _ preferences: HouseholdPreferences, _ keyPath: WritableKeyPath<HouseholdPreferences, Value>
    ) -> Binding<Value> {
        Binding(
            get: { preferences[keyPath: keyPath] },
            set: { value in
                var next = preferences
                next[keyPath: keyPath] = value
                Task { await store.setPreferences(next) }
            }
        )
    }
}
