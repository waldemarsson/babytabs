import Foundation
import Testing

// The Xcode test plans pin TZ to Pacific/Auckland (10–12 h ahead of Stockholm), so a helper that
// reads the device zone lands on a different calendar date. This fails if a plan drops it.
struct TestHarnessZone {
    @Test func processZoneIsAuckland() {
        #expect(TimeZone.current.identifier == "Pacific/Auckland")
    }
}
