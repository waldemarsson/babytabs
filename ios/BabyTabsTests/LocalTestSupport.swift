import BabyTabsCore
import Foundation
import SwiftData

@testable import BabyTabs

/// ISO-8601 UTC date parser used across unit tests.
nonisolated enum APIDate {
    static func parse(_ string: String) -> Date? {
        let withFrac = ISO8601DateFormatter()
        withFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFrac.date(from: string) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: string)
    }
}

/// Shared in-memory `LocalStore` + `AppSession` factory for unit tests.
@MainActor
struct LocalTestEnv {
    let container: ModelContainer
    let defaults: UserDefaults
    let profile: LocalProfileStore
    let store: LocalStore
    let session: AppSession

    init(
        caregiverName: String? = "Alex",
        language: String = "en",
        now: @escaping () -> Date = { .now }
    ) throws {
        container = try LocalModelContainer.make(inMemory: true)
        defaults = UserDefaults(suiteName: "babytabs-test-\(UUID().uuidString)")!
        profile = LocalProfileStore(defaults: defaults)
        profile.language.setLanguage(language)
        profile.setName(caregiverName)
        store = LocalStore(container: container, profile: profile, now: now)
        session = AppSession(store: store, profile: profile)
    }

    @discardableResult
    func seedBaby(
        name: String = "Freja",
        birthDate: String = "2026-06-01",
        dueDate: String? = nil,
        avatarColor: AvatarColor = .sage
    ) throws -> Baby {
        if try store.household() == nil {
            _ = try store.createHousehold()
        }
        return try store.addBaby(name: name, birthDate: birthDate, dueDate: dueDate, avatarColor: avatarColor)
    }
}
