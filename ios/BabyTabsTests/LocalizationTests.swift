import Foundation
import Testing

@testable import BabyTabs

/// The String Catalog compiles to one table per language; a key without an `sv` unit is missing
/// from the Swedish table and would show in English.
@Suite struct LocalizationTests {
    private func keys(_ language: String) throws -> Set<String> {
        let bundle = try #require(Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)))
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
}
