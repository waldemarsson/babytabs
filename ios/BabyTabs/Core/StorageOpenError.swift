import CoreData
import Foundation
import SwiftData

/// Why the on-disk SwiftData store could not be opened, reduced to error domains and numeric codes
/// so logs and the recovery screen never carry sandbox paths or family data.
nonisolated struct StorageOpenError: Error, Equatable, Sendable {
    enum Category: String, Sendable {
        case diskFull, fileProtection, migration, corrupted, unknown
    }

    let category: Category
    /// `(domain, code)` pairs along the error chain, e.g. `NSCocoaErrorDomain (134080) · NSSQLiteErrorDomain (11)`.
    let diagnosticCode: String

    var logSummary: String { "category=\(category.rawValue) error=\(diagnosticCode)" }

    private static let maxDepth = 8
    private static let sqliteDomain = "NSSQLiteErrorDomain"

    /// Walks the error and its underlying, detailed and embedded SQLite errors (depth-first, at most
    /// `maxDepth` levels); the first entry with a specific category wins, so generic wrappers such as
    /// `NSPersistentStoreOpenError` defer to their cause.
    static func classify(_ error: any Error) -> StorageOpenError {
        var entries: [Entry] = []
        collect(error, depth: 0, into: &entries)
        let category = entries.lazy.compactMap(\.category).first ?? .unknown
        let code = entries.map { "\($0.domain) (\($0.code))" }.joined(separator: " · ")
        return StorageOpenError(category: category, diagnosticCode: code)
    }

    private struct Entry: Equatable {
        let domain: String
        let code: Int
        let category: Category?

        static func == (lhs: Entry, rhs: Entry) -> Bool { lhs.domain == rhs.domain && lhs.code == rhs.code }
    }

    private static func collect(_ error: any Error, depth: Int, into entries: inout [Entry]) {
        guard depth < maxDepth else { return }
        let ns = error as NSError
        var schemaError = false
        if let swiftData = error as? SwiftDataError {
            schemaError = [.backwardMigration, .unknownSchema].contains(swiftData)
            if #available(iOS 27.0, *), swiftData == .unknownDataStoreSchema { schemaError = true }
        }
        append(
            Entry(domain: ns.domain, code: ns.code, category: schemaError ? .migration : category(ns.domain, ns.code)),
            to: &entries)
        if let sqlite = (ns.userInfo[sqliteDomain] as? NSNumber)?.intValue {
            append(Entry(domain: sqliteDomain, code: sqlite, category: category(sqliteDomain, sqlite)), to: &entries)
        }
        let detailed = ns.userInfo[NSDetailedErrorsKey] as? [any Error] ?? []
        for child in ns.underlyingErrors + detailed {
            collect(child, depth: depth + 1, into: &entries)
        }
    }

    private static func append(_ entry: Entry, to entries: inout [Entry]) {
        if !entries.contains(entry) { entries.append(entry) }
    }

    /// Codes from the iOS SDK's `CoreDataErrors.h`, `FoundationErrors.h` and `sqlite3.h`.
    private static func category(_ domain: String, _ code: Int) -> Category? {
        switch domain {
        case NSCocoaErrorDomain:
            switch code {
            case NSFileWriteOutOfSpaceError: .diskFull
            case NSFileReadNoPermissionError, NSFileWriteNoPermissionError: .fileProtection
            case NSPersistentStoreIncompatibleSchemaError, NSPersistentStoreIncompatibleVersionHashError,
                NSMigrationError...NSEntityMigrationPolicyError:
                .migration
            case NSPersistentStoreInvalidTypeError, NSPersistentStoreTypeMismatchError: .corrupted
            default: nil
            }
        case NSPOSIXErrorDomain:
            switch Int32(truncatingIfNeeded: code) {
            case ENOSPC: .diskFull
            case EPERM, EACCES: .fileProtection
            default: nil
            }
        case sqliteDomain:
            // Extended result codes keep the primary code in their low byte.
            switch code & 0xFF {
            case 13: .diskFull  // SQLITE_FULL
            case 3, 14, 23: .fileProtection  // SQLITE_PERM, SQLITE_CANTOPEN, SQLITE_AUTH
            case 11, 26: .corrupted  // SQLITE_CORRUPT, SQLITE_NOTADB
            default: nil
            }
        default:
            nil
        }
    }
}

nonisolated extension LocalModelContainer {
    static func open(inMemory: Bool = false, url: URL? = nil) -> Result<ModelContainer, StorageOpenError> {
        Result { try make(inMemory: inMemory, url: url) }.mapError(StorageOpenError.classify)
    }
}
