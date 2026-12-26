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

    @Test func widgetExtensionHasCompleteEnglishAndSwedishTables() throws {
        let widgets = try #require(Self.widgets, "BabyTabsWidgets.appex in PlugIns")
        let en = try keys("en", in: widgets)
        let sv = try keys("sv", in: widgets)
        #expect(!en.isEmpty)
        #expect(!sv.isEmpty)
        #expect(en.subtracting(sv).sorted() == [])
    }
}
