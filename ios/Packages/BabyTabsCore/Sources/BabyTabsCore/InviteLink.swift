import Foundation

/// Finds an iCloud share link in pasted text (SWF-198).
public enum InviteLink {
    public static func find(in text: String) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return nil
        }
        return detector.matches(in: text, range: NSRange(text.startIndex..., in: text))
            .lazy.compactMap { $0.url.flatMap(shareLink) }.first
    }

    /// iCloud's own links only, whatever app shared them: only the share itself says which app it is for.
    private static func shareLink(_ url: URL) -> URL? {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
            ["http", "https"].contains(parts.scheme?.lowercased()),
            let host = parts.host?.lowercased(),
            ["icloud.com", "icloud.com.cn"].contains(where: { host == $0 || host.hasSuffix("." + $0) }),
            parts.path.hasPrefix("/share/") || host.hasPrefix("share.")
        else { return nil }
        // Written without a scheme, the detector says http.
        parts.scheme = "https"
        return parts.url
    }
}
