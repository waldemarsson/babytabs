import Foundation
import Testing

@testable import BabyTabsCore

/// SWF-198 AC7: the invite link in whatever was pasted.
struct InviteLinkTests {
    private let link = "https://www.icloud.com/share/0aBcD_ef-123#BabyTabs_household"

    @Test(arguments: [
        "%@", "  %@\n", "Join us in BabyTabs: %@", "Here (%@), see you!", "%@.",
        "https://example.com/share/1 and https://www.icloud.com/notes/2, then %@",
    ])
    func findsTheLink(text: String) {
        #expect(InviteLink.find(in: text.replacing("%@", with: link))?.absoluteString == link)
    }

    @Test func aLinkWithoutASchemeWorks() {
        #expect(InviteLink.find(in: "www.icloud.com/share/0abc")?.absoluteString == "https://www.icloud.com/share/0abc")
    }

    @Test func chinasICloudCounts() {
        #expect(InviteLink.find(in: "https://www.icloud.com.cn/share/0abc") != nil)
    }

    @Test(arguments: [
        "", "hello", "https://example.com/share/0abc", "https://www.icloud.com/notes/0abc",
        "https://noticloud.com/share/0abc", "https://icloud.com.example.com/share/0abc",
    ])
    func otherTextHasNone(text: String) {
        #expect(InviteLink.find(in: text) == nil)
    }
}
