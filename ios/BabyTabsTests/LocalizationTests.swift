import Foundation
import Testing

@testable import BabyTabs

/// The String Catalog compiles to one table per language; a key without an `sv` unit is missing
/// from the Swedish table and would show in English.
@Suite struct LocalizationTests {
    private static var widgets: Bundle? {
        Bundle.main.builtInPlugInsURL.flatMap { Bundle(url: $0.appending(path: "BabyTabsWidgets.appex")) }
    }

    private func keys(_ language: String, in rootBundle: Bundle = .main) throws -> Set<String> {
        let bundle = try #require(
            rootBundle.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)))
        var keys = Set<String>()
        for table in ["Localizable.strings", "Localizable.stringsdict"] {
            guard let url = bundle.url(forResource: table, withExtension: nil) else { continue }
            keys.formUnion((NSDictionary(contentsOf: url) as? [String: Any] ?? [:]).keys)
        }
        return keys
    }

    @Test func everyEnglishKeyHasASwedishTranslation() throws {
        let en = try keys("en")
        let sv = try keys("sv")
        #expect(!en.isEmpty)
        #expect(en.subtracting(sv).sorted() == [])
    }

    /// SWF-172 AC5: breastfeeding is split in sides; "segment" is the code's word.
    @Test(arguments: ["en", "sv"])
    func noCopySaysSegment(language: String) throws {
        let path = try #require(Bundle.main.path(forResource: language, ofType: "lproj"))
        let table = try #require(
            NSDictionary(contentsOfFile: path + "/Localizable.strings") as? [String: String])
        #expect(table.values.filter { $0.localizedCaseInsensitiveContains("segment") } == [])
    }

    /// SWF-176 AC21: the monitor speaks of iPhones, rooms and sounds. The development notes may say "gränstestande".
    @Test(arguments: [
        ("en", ["station", "trigger", "sensitivity", "nursery", "streams"]),
        ("sv", ["babystation", "föräldrastation", "känslighet", "barnrummet", "gräns"]),
    ])
    func noCopyUsesTheMonitorsTechnicalTerms(language: String, words: [String]) throws {
        let path = try #require(Bundle.main.path(forResource: language, ofType: "lproj"))
        for table in ["Localizable", "InfoPlist"] {
            let texts = try #require(NSDictionary(contentsOfFile: "\(path)/\(table).strings") as? [String: String])
            let found = texts.filter { key, text in
                // "Begränsat" (restricted) is another word.
                let text = text.replacing("begräns", with: "")
                return !key.hasPrefix("leaps.") && !key.hasPrefix("development.")
                    && words.contains { text.localizedCaseInsensitiveContains($0) }
            }
            #expect(!texts.isEmpty && found.isEmpty, "\(found)")
        }
        let question = Bundle.main.infoDictionary?["NSMicrophoneUsageDescription"] as? String
        #expect(question?.contains("leave this iPhone with your baby") == true)
    }

    @Test func widgetExtensionHasCompleteEnglishAndSwedishTables() throws {
        let widgets = try #require(Self.widgets, "BabyTabsWidgets.appex in PlugIns")
        let en = try keys("en", in: widgets)
        let sv = try keys("sv", in: widgets)
        #expect(!en.isEmpty)
        #expect(!sv.isEmpty)
        #expect(en.subtracting(sv).sorted() == [])
    }

    @Test(
        "Settings counts babies in the singular for one",
        arguments: [
            ("en", 0, "0 babies"), ("en", 1, "1 baby"), ("en", 2, "2 babies"),
            ("sv", 0, "0 barn"), ("sv", 1, "1 barn"), ("sv", 2, "2 barn"),
        ])
    func babiesCount(language: String, count: Int, expected: String) throws {
        let bundle = try #require(Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)))
        #expect(String(localized: "\(count) babies", bundle: bundle) == expected)
    }
}
