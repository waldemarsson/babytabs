import CoreFoundation
import Foundation
import SwiftData

/// Moves the SwiftData store and the `babytabs-*` settings into the App Group (SWF-73), once, so the
/// widget extension reads the same data. Nothing is ever moved: the legacy store is copied, staged and
/// promoted, and removed only after the group copy opened cleanly, so a failure at any step leaves
/// the old store as it was and the recovery screen (SWF-64) retries the whole migration.
nonisolated enum SharedStorage {
    static let storeName = "default.store"
    static let sidecarSuffixes = ["", "-wal", "-shm"]
    static let sentinelName = ".migration-complete"
    static let stagingName = "migration-staging"
    static let defaultsSentinelKey = "babytabs-defaults-migrated-v1"
    static let keyPrefix = "babytabs-"
    static let selectedBabyKey = "babytabs-selected-baby"
    static let widgetPendingSyncKey = "babytabs-widget-pending-sync-events"
    static let widgetWriteNotification = "com.narvallabs.babytabs.widget-write"
    static let sleepWidgetKind = "SleepStatusWidget"
    /// The group container is missing: the entitlement or the provisioning profile lacks the group.
    static let missingContainer = StorageOpenError(
        category: .fileProtection, diagnosticCode: "com.narvallabs.babytabs.appgroup (1)")
    /// The app hasn't created the shared store in the App Group yet.
    static let missingWidgetStore = StorageOpenError(
        category: .unknown, diagnosticCode: "com.narvallabs.babytabs.widget (1)")

    /// `Library/Application Support`, where SwiftData's default configuration keeps `default.store`.
    static func applicationSupport(in root: URL) -> URL {
        root.appending(path: "Library/Application Support", directoryHint: .isDirectory)
    }

    /// Opens the group store at an explicit URL (an App Group entitlement changes where SwiftData's
    /// implicit default resolves), migrating the sandbox store first when there is one.
    static func openStore(
        groupContainer: URL?,
        legacyDirectory: URL,
        fileManager: FileManager = .default,
        open: (URL) -> Result<ModelContainer, StorageOpenError> = { LocalModelContainer.open(url: $0) }
    ) -> Result<ModelContainer, StorageOpenError> {
        guard let groupContainer else { return .failure(missingContainer) }
        let directory = applicationSupport(in: groupContainer)
        let groupStore = directory.appending(path: storeName)
        let sentinel = directory.appending(path: sentinelName)
        let legacyStore = legacyDirectory.appending(path: storeName)
        let hasLegacy = fileManager.fileExists(atPath: legacyStore.path)

        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            return .failure(StorageOpenError.classify(error))
        }
        guard hasLegacy, !fileManager.fileExists(atPath: sentinel.path) else {
            let result = open(groupStore)
            // A cleanup that failed after an earlier migration gets another try.
            if hasLegacy, case .success = result { removeStore(in: legacyDirectory, fileManager: fileManager) }
            return result
        }

        let staging = directory.appending(path: stagingName, directoryHint: .isDirectory)
        do {
            // A crash mid-migration leaves staging or half-promoted files behind; start over.
            try? fileManager.removeItem(at: staging)
            removeStore(in: directory, fileManager: fileManager)
            try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)
            var staged: [String] = []
            for suffix in sidecarSuffixes {
                let name = storeName + suffix
                let source = legacyDirectory.appending(path: name)
                guard fileManager.fileExists(atPath: source.path) else { continue }
                try fileManager.copyItem(at: source, to: staging.appending(path: name))
                staged.append(name)
            }
            for name in staged {
                try fileManager.moveItem(at: staging.appending(path: name), to: directory.appending(path: name))
            }
            try? fileManager.removeItem(at: staging)
        } catch {
            try? fileManager.removeItem(at: staging)
            removeStore(in: directory, fileManager: fileManager)
            return .failure(StorageOpenError.classify(error))
        }

        switch open(groupStore) {
        case .success(let container):
            // Only once the copy opened: until then the legacy store stays the source of truth.
            // The legacy store goes even if the sentinel can't be written: left behind without it, the
            // next launch would copy it over what was logged since.
            fileManager.createFile(atPath: sentinel.path, contents: Data())
            removeStore(in: legacyDirectory, fileManager: fileManager)
            return .success(container)
        case .failure(let failure):
            removeStore(in: directory, fileManager: fileManager)
            return .failure(failure)
        }
    }

    /// Best effort: `default.store` and its sidecars.
    private static func removeStore(in directory: URL, fileManager: FileManager) {
        for suffix in sidecarSuffixes {
            try? fileManager.removeItem(at: directory.appending(path: storeName + suffix))
        }
    }

    // MARK: Settings

    /// Copies every `babytabs-*` setting this iPhone stored before the App Group into the shared suite,
    /// once; a value already in the shared suite is newer and stays.
    static func migrateDefaults(from legacy: [String: Any], to shared: UserDefaults, sharedDomain: String) {
        guard !shared.bool(forKey: defaultsSentinelKey) else { return }
        let existing = shared.persistentDomain(forName: sharedDomain) ?? [:]
        for (key, value) in legacy where key.hasPrefix(keyPrefix) && existing[key] == nil {
            shared.set(value, forKey: key)
        }
        shared.set(true, forKey: defaultsSentinelKey)
    }

    /// The suite the app and its widgets share, migrated. Falls back to `.standard` only if the
    /// suite can't be created (an invalid name), never silently in a misconfigured build.
    static func sharedDefaults() -> UserDefaults {
        guard let shared = UserDefaults(suiteName: AppGroup.identifier) else { return .standard }
        let legacy = Bundle.main.bundleIdentifier.flatMap { UserDefaults.standard.persistentDomain(forName: $0) }
        migrateDefaults(from: legacy ?? [:], to: shared, sharedDomain: AppGroup.identifier)
        #if DEBUG
        applyLaunchArguments(to: shared)
        #endif
        return shared
    }

    /// Opens the App Group store directly for the widget extension without running legacy migration
    /// or creating an empty store before the main app has set it up.
    static func openWidgetStore(
        groupContainer: URL?,
        fileManager: FileManager = .default,
        open: (URL) -> Result<ModelContainer, StorageOpenError> = { LocalModelContainer.open(url: $0) }
    ) -> Result<ModelContainer, StorageOpenError> {
        guard let groupContainer else { return .failure(missingContainer) }
        let groupStore = applicationSupport(in: groupContainer).appending(path: storeName)
        guard fileManager.fileExists(atPath: groupStore.path) else {
            return .failure(missingWidgetStore)
        }
        return open(groupStore)
    }

    /// The App Group suite read by the widget extension (never writes the app's migration sentinel).
    static func widgetDefaults() -> UserDefaults {
        UserDefaults(suiteName: AppGroup.identifier) ?? .standard
    }

    /// Records a widget-written sleep event UUID (deduplicated) so `AppSession` uploads it on wake,
    /// including already-synced (`ckSystemFields != nil`) stopped sleeps.
    static func enqueueWidgetPendingSync(eventId: UUID, defaults: UserDefaults) {
        let key = eventId.uuidString.lowercased()
        var pending = defaults.stringArray(forKey: widgetPendingSyncKey) ?? []
        if !pending.contains(key) {
            pending.append(key)
            defaults.set(pending, forKey: widgetPendingSyncKey)
        }
    }

    /// Reads and clears queued widget-written event UUIDs in order.
    static func drainWidgetPendingSync(defaults: UserDefaults) -> [UUID] {
        guard let raw = defaults.stringArray(forKey: widgetPendingSyncKey), !raw.isEmpty else {
            return []
        }
        defaults.removeObject(forKey: widgetPendingSyncKey)
        var seen: Set<UUID> = []
        return raw.compactMap(UUID.init(uuidString:)).filter { seen.insert($0).inserted }
    }

    /// Signals the main app across processes that the widget wrote to the shared store.
    static func postWidgetWriteNotification() {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName(widgetWriteNotification as CFString),
            nil,
            nil,
            true
        )
    }

    #if DEBUG
    /// `-babytabs-*` launch arguments land only in `.standard`'s argument domain, not in a named
    /// suite: copy them over so UI and screenshot tests keep pinning language, time zone and switches.
    static func applyLaunchArguments(
        _ arguments: [String: Any] = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain),
        to shared: UserDefaults
    ) {
        for (key, value) in arguments where key.hasPrefix(keyPrefix) { shared.set(value, forKey: key) }
    }
    #endif
}
