import Foundation
import Testing

@testable import BabyTabs

@MainActor
struct LanguageSettingTests {
    private let defaults = UserDefaults(suiteName: "language-\(UUID().uuidString)")!

    @Test func defaultsToSwedishBeforeAnyChoice() {
        let setting = LanguageSetting(defaults: defaults)
        #expect(setting.code == "sv")
        #expect(setting.locale.identifier == "sv-SE")
    }

    @Test func setLanguageSwitchesAndPersists() {
        LanguageSetting(defaults: defaults).setLanguage("en")
        let relaunched = LanguageSetting(defaults: defaults)
        #expect(relaunched.code == "en")
        #expect(relaunched.locale.identifier == "en-US")
    }

    @Test(arguments: ["de", "", "EN", "sv-SE"])
    func setLanguageIgnoresUnsupportedCodes(code: String) {
        let setting = LanguageSetting(defaults: defaults)
        setting.setLanguage("en")
        setting.setLanguage(code)
        #expect(setting.code == "en")
        #expect(LanguageSetting(defaults: defaults).code == "en")
    }

    @Test func anUnsupportedStoredValueFallsBackToTheDefault() {
        defaults.set("de", forKey: LanguageSetting.storageKey)
        #expect(LanguageSetting(defaults: defaults).code == "sv")
    }
}

/// The String Catalog compiles to per-language tables carrying the PWA's wording.
struct StringCatalogTests {
    @Test(arguments: [
        ("en", "Try again", "Try again"),
        ("sv", "Try again", "Försök igen"),
        ("en", "Can't reach BabyTabs", "Can't reach BabyTabs"),
        ("sv", "Can't reach BabyTabs", "Når inte BabyTabs"),
        ("en", "Send code", "Send code"),
        ("sv", "Send code", "Skicka kod"),
        ("sv", "Enter a valid email address.", "Ange en giltig e-postadress."),
        (
            "sv", "No household has that code. Check it and try again.",
            "Inget hushåll har den koden. Kontrollera den och försök igen."
        ),
        ("sv", "Something went wrong", "Något gick fel"),
        ("sv", "Language", "Språk"),
    ])
    func resolves(language: String, key: String, expected: String) throws {
        let path = try #require(Bundle.main.path(forResource: language, ofType: "lproj"))
        let bundle = try #require(Bundle(path: path))
        #expect(bundle.localizedString(forKey: key, value: "<missing>", table: nil) == expected)
    }
}
