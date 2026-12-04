import Foundation

/// Where the API lives. The per-configuration default is the `BabyTabsAPIBaseURL` key of
/// `ios/Config/Info-<Configuration>.plist`; `BABYTABS_API_URL` in the launch environment overrides it
/// (tests, and agents running the backend on another port).
nonisolated enum APIConfiguration {
    static let environmentKey = "BABYTABS_API_URL"
    static let infoPlistKey = "BabyTabsAPIBaseURL"

    static let baseURL = resolveBaseURL(
        environment: ProcessInfo.processInfo.environment,
        infoPlistValue: Bundle.main.object(forInfoDictionaryKey: infoPlistKey) as? String
    )

    /// The environment value when it is an absolute http(s) URL, else the Info.plist value; an
    /// invalid override is ignored silently because the app shows the URL it actually uses.
    static func resolveBaseURL(environment: [String: String], infoPlistValue: String?) -> URL {
        if let override = httpURL(environment[environmentKey]) {
            return override
        }
        guard let fallback = httpURL(infoPlistValue) else {
            fatalError("\(infoPlistKey) in Info.plist is missing or not an http(s) URL: \(infoPlistValue ?? "nil")")
        }
        return fallback
    }

    private static func httpURL(_ value: String?) -> URL? {
        guard var value = value?.trimmingCharacters(in: .whitespaces) else { return nil }
        while value.hasSuffix("/") { value.removeLast() }
        guard let url = URL(string: value),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              url.host()?.isEmpty == false
        else { return nil }
        return url
    }
}
