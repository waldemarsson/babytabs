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

    /// SWF-172 AC9: time pickers use 24 hours in both languages.
    @Test(arguments: ["en-US", "sv-SE"])
    func pickerLocaleIsAlways24Hours(tag: String) {
        let locale = LanguageSetting.pickerLocale(Locale(identifier: tag))
        #expect(locale.hourCycle == .zeroToTwentyThree)
        #expect(locale.language.languageCode?.identifier == String(tag.prefix(2)))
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
        (
            "en", "Import a BabyTabs backup (JSON). Anything already here is kept.",
            "Import a BabyTabs backup (JSON). Anything already here is kept."
        ),
        (
            "sv", "Import a BabyTabs backup (JSON). Anything already here is kept.",
            "Importera en BabyTabs-säkerhetskopia (JSON). Det som redan finns här behålls."
        ),
        ("sv", "Something went wrong", "Något gick fel"),
        ("sv", "Language", "Språk"),
        // SWF-64 storage recovery screen
        ("en", "Couldn’t open local storage", "Couldn’t open local storage"),
        ("sv", "Couldn’t open local storage", "Kunde inte öppna lokal lagring"),
        (
            "en", "BabyTabs couldn’t open the data stored on this iPhone. Nothing was deleted.",
            "BabyTabs couldn’t open the data stored on this iPhone. Nothing was deleted."
        ),
        (
            "sv", "BabyTabs couldn’t open the data stored on this iPhone. Nothing was deleted.",
            "BabyTabs kunde inte öppna datan som sparats på den här iPhonen. Inget har tagits bort."
        ),
        (
            "en", "Your iPhone appears to be out of storage space. Free up space in Settings, then try again.",
            "Your iPhone appears to be out of storage space. Free up space in Settings, then try again."
        ),
        (
            "sv", "Your iPhone appears to be out of storage space. Free up space in Settings, then try again.",
            "Lagringsutrymmet på din iPhone verkar vara fullt. Frigör utrymme i Inställningar och försök igen."
        ),
        (
            "en", "Local storage is currently locked or unavailable. Unlock your iPhone and try again.",
            "Local storage is currently locked or unavailable. Unlock your iPhone and try again."
        ),
        (
            "sv", "Local storage is currently locked or unavailable. Unlock your iPhone and try again.",
            "Lokal lagring är tillfälligt låst eller otillgänglig. Lås upp din iPhone och försök igen."
        ),
        (
            "en", "This version of BabyTabs couldn’t read the existing local database. Update the app and try again.",
            "This version of BabyTabs couldn’t read the existing local database. Update the app and try again."
        ),
        (
            "sv", "This version of BabyTabs couldn’t read the existing local database. Update the app and try again.",
            "Den här versionen av BabyTabs kunde inte läsa den lokala databasen. Uppdatera appen och försök igen."
        ),
        (
            "en",
            "Check that your iPhone has free storage space, then try again. If this keeps happening, share the error code below.",
            "Check that your iPhone has free storage space, then try again. If this keeps happening, share the error code below."
        ),
        (
            "sv",
            "Check that your iPhone has free storage space, then try again. If this keeps happening, share the error code below.",
            "Kontrollera att det finns ledigt lagringsutrymme på din iPhone och försök igen. Om problemet kvarstår, dela felkoden nedan."
        ),
        ("en", "Error details", "Error details"),
        ("sv", "Error details", "Felinformation"),
        ("en", "Still couldn’t open local storage.", "Still couldn’t open local storage."),
        ("sv", "Still couldn’t open local storage.", "Kunde fortfarande inte öppna lokal lagring."),
    ])
    func resolves(language: String, key: String, expected: String) throws {
        let path = try #require(Bundle.main.path(forResource: language, ofType: "lproj"))
        let bundle = try #require(Bundle(path: path))
        #expect(bundle.localizedString(forKey: key, value: "<missing>", table: nil) == expected)
    }
}
