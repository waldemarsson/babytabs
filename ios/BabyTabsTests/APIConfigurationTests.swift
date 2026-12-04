import Foundation
import Testing
@testable import BabyTabs

struct APIConfigurationTests {
    private let plist = "http://localhost:8080"

    private func resolve(_ env: String?, plist: String? = nil) -> String {
        let environment = env.map { [APIConfiguration.environmentKey: $0] } ?? [:]
        return APIConfiguration.resolveBaseURL(environment: environment, infoPlistValue: plist ?? self.plist).absoluteString
    }

    @Test func environmentOverrideWins() {
        #expect(resolve("http://localhost:18080") == "http://localhost:18080")
        #expect(resolve("https://example.test/base") == "https://example.test/base")
    }

    @Test(arguments: [nil, "", "   ", "localhost:18080", "ftp://localhost:18080", "not a url", "http://"])
    func invalidEnvironmentFallsBackToInfoPlist(env: String?) {
        #expect(resolve(env) == "http://localhost:8080")
    }

    @Test func trailingSlashIsStripped() {
        #expect(resolve("http://localhost:18080/") == "http://localhost:18080")
        #expect(resolve(nil, plist: "https://babytabs.internal.example.com/") == "https://babytabs.internal.example.com")
    }

    // Unit tests are hosted in the Debug app, so its merged Info.plist is Bundle.main's.
    @Test func debugInfoPlistCarriesTheLocalBackend() {
        #expect(Bundle.main.object(forInfoDictionaryKey: APIConfiguration.infoPlistKey) as? String == "http://localhost:8080")
    }
}
