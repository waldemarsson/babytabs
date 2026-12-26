import Testing

@testable import BabyTabsCore

/// SWF-183 AC3–AC5: a reminder's options show only while it is on and can work.
@Suite struct ReminderRowStateTests {
    @Test(
        arguments: [
            (false, true, false, .off), (true, true, false, .on),
            (false, false, false, .unavailable), (true, false, false, .unavailable), (true, false, true, .unavailable),
            (false, true, true, .off), (true, true, true, .off),
        ] as [(Bool, Bool, Bool, ReminderRowState)])
    func state(chosen: Bool, possible: Bool, refused: Bool, expected: ReminderRowState) {
        #expect(ReminderRowState(chosen: chosen, possible: possible, refused: refused) == expected)
    }
}
