import Foundation
import Observation

/// The app's UI language, applied at the root as `\.locale`. Mirrors the PWA's i18n state: Swedish
/// until someone chooses, unsupported codes ignored (like `adoptServerLocale`). From I2 the
/// account's `language` drives `setLanguage`.
@Observable
final class LanguageSetting {
    nonisolated static let supported = ["en", "sv"]
    static let storageKey = "babytabs-locale"
    private static let defaultCode = "sv"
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

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let stored = defaults.string(forKey: Self.storageKey)
        code = stored.flatMap { Self.supported.contains($0) ? $0 : nil } ?? Self.defaultCode
    }

    func setLanguage(_ code: String) {
        guard Self.supported.contains(code) else { return }
        let changed = self.code != code
        self.code = code
        defaults.set(code, forKey: Self.storageKey)
        if changed { onChange?() }
    }
}
