import Foundation
import SwiftData
import Testing

@testable import BabyTabs

/// SWF-64: store-open failures reduce to a category and a path-free `(domain, code)` chain.
struct StorageOpenErrorTests {
    private func cocoa(_ code: Int, _ userInfo: [String: Any] = [:]) -> NSError {
        NSError(domain: NSCocoaErrorDomain, code: code, userInfo: userInfo)
    }

    @Test(arguments: [
        (NSError(domain: NSCocoaErrorDomain, code: NSFileWriteOutOfSpaceError), StorageOpenError.Category.diskFull),
        (NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC)), .diskFull),
        (NSError(domain: "NSSQLiteErrorDomain", code: 13), .diskFull),
        (NSError(domain: NSCocoaErrorDomain, code: NSFileReadNoPermissionError), .fileProtection),
        (NSError(domain: NSCocoaErrorDomain, code: NSFileWriteNoPermissionError), .fileProtection),
        (NSError(domain: NSPOSIXErrorDomain, code: Int(EPERM)), .fileProtection),
        (NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES)), .fileProtection),
        (NSError(domain: "NSSQLiteErrorDomain", code: 3), .fileProtection),
        (NSError(domain: "NSSQLiteErrorDomain", code: 14), .fileProtection),
        (NSError(domain: "NSSQLiteErrorDomain", code: 23), .fileProtection),
        (NSError(domain: NSCocoaErrorDomain, code: 134_020), .migration),
        (NSError(domain: NSCocoaErrorDomain, code: 134_100), .migration),
        (NSError(domain: NSCocoaErrorDomain, code: 134_110), .migration),
        (NSError(domain: NSCocoaErrorDomain, code: 134_170), .migration),
        (NSError(domain: NSCocoaErrorDomain, code: 134_000), .corrupted),
        (NSError(domain: NSCocoaErrorDomain, code: 134_010), .corrupted),
        (NSError(domain: "NSSQLiteErrorDomain", code: 11), .corrupted),
        (NSError(domain: "NSSQLiteErrorDomain", code: 26), .corrupted),
        (NSError(domain: NSCocoaErrorDomain, code: 134_080), .unknown),
        (NSError(domain: "SomeOtherDomain", code: 7), .unknown),
    ])
    func classifiesSingleErrors(error: NSError, expected: StorageOpenError.Category) {
        let failure = StorageOpenError.classify(error)
        #expect(failure.category == expected)
        #expect(failure.diagnosticCode == "\(error.domain) (\(error.code))")
    }

    @Test(arguments: [SwiftDataError.backwardMigration, .unknownSchema])
    func swiftDataSchemaErrorsAreMigration(error: SwiftDataError) {
        #expect(StorageOpenError.classify(error).category == .migration)
    }

    @available(iOS 27.0, *)
    @Test func unknownDataStoreSchemaIsMigration() {
        #expect(StorageOpenError.classify(SwiftDataError.unknownDataStoreSchema).category == .migration)
    }

    @Test func genericWrapperDefersToAnUnderlyingCause() {
        let error = cocoa(134_080, [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC))])
        let failure = StorageOpenError.classify(error)
        #expect(failure.category == .diskFull)
        #expect(failure.diagnosticCode == "NSCocoaErrorDomain (134080) · NSPOSIXErrorDomain (28)")
        #expect(failure.logSummary == "category=diskFull error=NSCocoaErrorDomain (134080) · NSPOSIXErrorDomain (28)")
    }

    @Test func swiftDataLoadIssueDefersToItsCause() {
        let wrapped = SwiftDataError.loadIssueModelContainer as NSError
        #expect(StorageOpenError.classify(wrapped).category == .unknown)
        let error = cocoa(
            134_180,
            [
                NSUnderlyingErrorKey: wrapped,
                NSMultipleUnderlyingErrorsKey: [NSError(domain: NSCocoaErrorDomain, code: 134_100)],
            ])
        #expect(StorageOpenError.classify(error).category == .migration)
    }

    @Test func readsEmbeddedSQLiteCodeAndDetailedErrors() {
        let embedded = cocoa(134_180, ["NSSQLiteErrorDomain": NSNumber(value: 11)])
        #expect(StorageOpenError.classify(embedded).category == .corrupted)
        #expect(
            StorageOpenError.classify(embedded).diagnosticCode
                == "NSCocoaErrorDomain (134180) · NSSQLiteErrorDomain (11)")

        let detailed = cocoa(134_080, ["NSDetailedErrors": [cocoa(NSFileReadNoPermissionError)]])
        #expect(StorageOpenError.classify(detailed).category == .fileProtection)
    }

    @Test func extendedSQLiteCodesUseTheirPrimaryCode() {
        // SQLITE_CORRUPT_INDEX (779) is SQLITE_CORRUPT (11) in its low byte.
        #expect(StorageOpenError.classify(NSError(domain: "NSSQLiteErrorDomain", code: 779)).category == .corrupted)
    }

    @Test func neverIncludesPathsOrDescriptions() {
        let path = "/var/mobile/Containers/Data/Application/X/Library/Application Support/default.store"
        let error = cocoa(
            134_080,
            [
                NSFilePathErrorKey: path,
                NSLocalizedDescriptionKey: "Freja's store at \(path) is broken",
                NSUnderlyingErrorKey: NSError(
                    domain: NSPOSIXErrorDomain, code: Int(EACCES), userInfo: [NSFilePathErrorKey: path]),
            ])
        let failure = StorageOpenError.classify(error)
        for text in [failure.diagnosticCode, failure.logSummary] {
            #expect(!text.contains("/"))
            #expect(!text.contains("Freja"))
        }
        #expect(failure.category == .fileProtection)
    }

    @Test func deepChainsStopAtDepthEight() {
        var error = NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC))
        for level in (0..<20).reversed() {
            error = NSError(domain: "Level\(level)", code: level, userInfo: [NSUnderlyingErrorKey: error])
        }
        let failure = StorageOpenError.classify(error)
        #expect(failure.category == .unknown)
        #expect(failure.diagnosticCode.components(separatedBy: " · ").count == 8)
    }

    @Test func repeatedEntriesAreListedOnce() {
        let inner = cocoa(134_100)
        let error = cocoa(134_080, [NSUnderlyingErrorKey: inner, NSMultipleUnderlyingErrorsKey: [inner, inner]])
        #expect(
            StorageOpenError.classify(error).diagnosticCode
                == "NSCocoaErrorDomain (134080) · NSCocoaErrorDomain (134100)")
    }

    @Test func openSucceedsInMemory() {
        #expect((try? LocalModelContainer.open(inMemory: true).get()) != nil)
    }

    /// A regular file where the store's directory should be: the real SwiftData open fails.
    @Test func openFailsWithoutCrashingOnAnUnusableURL() throws {
        let blocker = FileManager.default.temporaryDirectory.appending(path: "swf64-\(UUID().uuidString)")
        try Data("not a directory".utf8).write(to: blocker)
        defer { try? FileManager.default.removeItem(at: blocker) }

        let result = LocalModelContainer.open(url: blocker.appending(path: "default.store"))
        guard case .failure(let failure) = result else {
            Issue.record("opened a store under a regular file")
            return
        }
        #expect(!failure.diagnosticCode.isEmpty)
        #expect(!failure.diagnosticCode.contains("/"))
        #expect(try Data(contentsOf: blocker) == Data("not a directory".utf8))
    }
}
