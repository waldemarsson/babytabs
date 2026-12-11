import BabyTabsCore
import Foundation
import Testing

// The String Catalog half of `DevelopmentNotesTests` (in BabyTabsCoreTests): it reads the app bundle.

/// The compiled String Catalog per language — what the TS tests read as `en`/`sv` dictionaries.
@Suite("the copy behind the development notes catalogue") struct DevelopmentNotesCopyTests {
    static let locales = ["en", "sv"]

    private func table(_ language: String) throws -> [String: String] {
        let bundle = try #require(
            Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)))
        let url = try #require(bundle.url(forResource: "Localizable.strings", withExtension: nil))
        return try #require(NSDictionary(contentsOf: url) as? [String: String])
    }

    @Test("has a name and a body for every entry, in both locales", arguments: locales)
    func nameAndBody(_ locale: String) throws {
        let table = try table(locale)
        for note in DevelopmentNotes.all {
            #expect(!(table["development.notes.\(note.key).name"] ?? "").isEmpty, "\(locale) \(note.key) name")
            #expect(!(table["development.notes.\(note.key).body"] ?? "").isEmpty, "\(locale) \(note.key) body")
        }
    }

    @Test("carries no note key the catalogue does not have", arguments: locales)
    func noOrphans(_ locale: String) throws {
        let keys = Set(DevelopmentNotes.all.map(\.key))
        let noteKeys = try table(locale).keys.filter { $0.hasPrefix("development.notes.") }
        #expect(!noteKeys.isEmpty)
        for key in noteKeys {
            let note = key.split(separator: ".").dropFirst(2).first.map(String.init) ?? ""
            #expect(keys.contains(note), "\(locale) has an orphan note \(key)")
        }
    }

    // The Today line is a single row: the longer of an en/sv pair is the one that has to fit.
    // UTF-16 length, like the PWA's `name.length`.
    @Test("keeps every name inside the one-line budget, in both locales", arguments: locales)
    func nameBudget(_ locale: String) throws {
        let table = try table(locale)
        for note in DevelopmentNotes.all {
            let name = table["development.notes.\(note.key).name"] ?? ""
            #expect(name.utf16.count <= DevelopmentNotes.maxNoteNameLength, "\(locale) \(note.key): \"\(name)\"")
        }
    }

    @Test("credits the two Swedish sources, and says which part is ours", arguments: locales)
    func sourceCredit(_ locale: String) throws {
        let table = try table(locale)
        let note = table["development.overview.sourceNote"] ?? ""
        #expect(note.contains("Rikshandboken"))
        #expect(note.contains("1177"))
        #expect(!(table["development.overview.sourceOwnWords"] ?? "").isEmpty)
    }
}
