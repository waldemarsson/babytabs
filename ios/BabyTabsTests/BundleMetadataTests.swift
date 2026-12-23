import Foundation
import Testing

@testable import BabyTabs

/// App Store Connect upload checks (ITMS-90022/90704, ITMS-91053, export compliance), read from
/// the app bundle hosting the unit tests.
struct BundleMetadataTests {
    private static var widgets: Bundle? {
        Bundle.main.builtInPlugInsURL.flatMap { Bundle(url: $0.appending(path: "BabyTabsWidgets.appex")) }
    }

    private func manifest(_ bundle: Bundle) throws -> [String: Any] {
        let url = try #require(bundle.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
        let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
        return try #require(plist as? [String: Any])
    }

    /// `1C8F.1`: the App Group suite shared with the widget extension (SWF-73).
    @Test func privacyManifestDeclaresUserDefaultsReason() throws {
        let manifest = try manifest(.main)

        #expect(manifest["NSPrivacyTracking"] as? Bool == false)
        #expect((manifest["NSPrivacyTrackingDomains"] as? [String])?.isEmpty == true)
        #expect((manifest["NSPrivacyCollectedDataTypes"] as? [Any])?.isEmpty == true)

        let apiTypes = try #require(manifest["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        #expect(apiTypes.count == 1)
        #expect(apiTypes.first?["NSPrivacyAccessedAPIType"] as? String == "NSPrivacyAccessedAPICategoryUserDefaults")
        #expect(apiTypes.first?["NSPrivacyAccessedAPITypeReasons"] as? [String] == ["CA92.1", "1C8F.1"])
    }

    @Test func widgetExtensionIsEmbeddedWithItsOwnPrivacyManifest() throws {
        let widgets = try #require(Self.widgets, "BabyTabsWidgets.appex in PlugIns")
        #expect(widgets.bundleIdentifier == "com.narvallabs.babytabs.widgets")
        let ext = widgets.object(forInfoDictionaryKey: "NSExtension") as? [String: Any]
        #expect(ext?["NSExtensionPointIdentifier"] as? String == "com.apple.widgetkit-extension")

        let manifest = try manifest(widgets)
        #expect(manifest["NSPrivacyTracking"] as? Bool == false)
        #expect((manifest["NSPrivacyCollectedDataTypes"] as? [Any])?.isEmpty == true)
        let apiTypes = try #require(manifest["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        #expect(apiTypes.first?["NSPrivacyAccessedAPIType"] as? String == "NSPrivacyAccessedAPICategoryUserDefaults")
        #expect(apiTypes.first?["NSPrivacyAccessedAPITypeReasons"] as? [String] == ["1C8F.1"])
    }

    @Test func supportsLiveActivitiesAndTheSleepDeepLinkScheme() {
        #expect(Bundle.main.object(forInfoDictionaryKey: "NSSupportsLiveActivities") as? Bool == true)
        let types = Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]]
        #expect(types?.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] } == ["babytabs"])
    }

    @Test func declaresNoNonExemptEncryption() {
        #expect(Bundle.main.object(forInfoDictionaryKey: "ITSAppUsesNonExemptEncryption") as? Bool == false)
    }

    /// Sleep sounds keep playing with the screen locked (SWF-74); sync still wakes on pushes.
    @Test func backgroundModesIncludeAudio() {
        let modes = Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String]
        #expect(Set(modes ?? []) == ["audio", "remote-notification"])
    }

    /// The baby monitor (SWF-155): without these iOS ends the app or silently finds nobody.
    @Test func declaresTheBabyMonitorsPermissionsAndService() throws {
        let services = Bundle.main.object(forInfoDictionaryKey: "NSBonjourServices") as? [String]
        #expect(services == [BonjourMonitorNetwork.serviceType])
        for key in ["NSMicrophoneUsageDescription", "NSLocalNetworkUsageDescription"] {
            let fallback = try #require(Bundle.main.infoDictionary?[key] as? String)
            let texts = try ["en", "sv"].map { language in
                let path = try #require(Bundle.main.path(forResource: language, ofType: "lproj"))
                return try #require(Bundle(path: path)).localizedString(forKey: key, value: nil, table: "InfoPlist")
            }
            #expect(texts[0] == fallback)
            #expect(texts[1] != texts[0] && texts[1] != key && !texts[1].isEmpty)
        }
    }

    @Test func appIconIsCompiled() {
        let icons = Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any]
        let primary = icons?["CFBundlePrimaryIcon"] as? [String: Any]
        #expect(primary?["CFBundleIconName"] as? String == "AppIcon")
    }
}
