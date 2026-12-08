import Foundation
import Observation

/// Local caregiver profile backed by `UserDefaults`, storing display name alongside UI language.
@Observable
final class LocalProfileStore {
    static let nameStorageKey = "babytabs-caregiver-name"

    private(set) var name: String?
    let language: LanguageSetting
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.language = LanguageSetting(defaults: defaults)
        self.name = Self.normalizedName(defaults.string(forKey: Self.nameStorageKey))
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
