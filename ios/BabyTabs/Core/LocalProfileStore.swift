import Foundation
import Observation

/// Local caregiver profile backed by `UserDefaults`, storing display name alongside UI language and
/// whether Today shows the nap prediction (SWF-59: per iPhone, never synced).
@Observable
final class LocalProfileStore {
    static let nameStorageKey = "babytabs-caregiver-name"
    static let napPredictionStorageKey = "babytabs-nap-prediction"

    private(set) var name: String?
    private(set) var showsNapPrediction: Bool
    let language: LanguageSetting
    @ObservationIgnored let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.language = LanguageSetting(defaults: defaults)
        self.name = Self.normalizedName(defaults.string(forKey: Self.nameStorageKey))
        self.showsNapPrediction = defaults.object(forKey: Self.napPredictionStorageKey) as? Bool ?? true
    }

    func setShowsNapPrediction(_ shows: Bool) {
        showsNapPrediction = shows
        defaults.set(shows, forKey: Self.napPredictionStorageKey)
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
