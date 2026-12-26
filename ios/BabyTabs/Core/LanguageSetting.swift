import Foundation
import Observation

/// The app's UI language, applied at the root as `\.locale`. Until someone chooses, a new iPhone gets the
/// first language in its own list that the app has (SWF-182). Unsupported codes are ignored.
@Observable
final class LanguageSetting {
    nonisolated static let supported = ["en", "sv"]
    static let storageKey = "babytabs-locale"
    private static let localeTags = ["en": "en-US", "sv": "sv-SE"]

    private(set) var code: String
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private let defaults: UserDefaults

    /// The app language's locale for time pickers: 24 hours whatever the iPhone's region or 12/24-hour
    /// setting, as every clock time in the app.
    nonisolated static func pickerLocale(_ locale: Locale) -> Locale {
        var components = Locale.Components(identifier: locale.language.languageCode == "sv" ? "sv_SE" : "en_GB")
        components.hourCycle = .zeroToTwentyThree
        return Locale(components: components)
    }

    var locale: Locale { Locale(identifier: Self.localeTags[code]!) }

    /// `preferredLanguages`: the iPhone's language list, in order.
    init(defaults: UserDefaults = .standard, preferredLanguages: [String] = Locale.preferredLanguages) {
        self.defaults = defaults
        let stored = defaults.string(forKey: Self.storageKey)
        if let stored, Self.supported.contains(stored) {
            code = stored
        } else if LocalProfileStore.savedName(in: defaults) != nil {
            // Set up before SWF-182, when the app was Swedish until someone chose: an update changes nothing.
            code = "sv"
        } else {
            code = Self.code(for: preferredLanguages)
        }
    }

    /// The first of the iPhone's languages the app has, whatever its region; English without any.
    private static func code(for preferredLanguages: [String]) -> String {
        preferredLanguages.lazy
            .compactMap { Locale.Language(identifier: $0).languageCode?.identifier }
            .first(where: supported.contains) ?? "en"
    }

    func setLanguage(_ code: String) {
        guard Self.supported.contains(code) else { return }
        let changed = self.code != code
        self.code = code
        defaults.set(code, forKey: Self.storageKey)
        if changed { onChange?() }
    }
}
