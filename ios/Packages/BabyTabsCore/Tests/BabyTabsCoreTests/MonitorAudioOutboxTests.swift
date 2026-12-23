import Foundation
import Testing

@testable import BabyTabsCore

/// SWF-155: slow network → old audio is dropped, never more than 1 s behind.
@Suite struct MonitorAudioOutboxTests {
    /// 100 ms of audio whose samples all carry `index`.
    private static func chunk(_ index: Int) -> [Int16] { [Int16](repeating: Int16(index), count: 1_600) }

    private static func indexes(_ messages: [MonitorMessage]) -> [Int] {
        messages.compactMap { if case .audio(let samples) = $0 { samples.first.map(Int.init) } else { nil } }
    }

    @Test func confirmedAudioFlowsUntouched() {
        var outbox = MonitorAudioOutbox()
        for index in 0..<100 {
            #expect(outbox.add(Self.chunk(index)) == [.audio(Self.chunk(index))])
            #expect(outbox.confirm().isEmpty)
        }
    }

    @Test func thePreRollArrivesWholeAndInOrder() {
        var outbox = MonitorAudioOutbox()
        let preRoll = (0..<16_000).map { Int16(truncatingIfNeeded: $0) }
        var received: [Int16] = []
        var messages = outbox.add(preRoll)
        while !messages.isEmpty {
            guard case .audio(let samples) = messages.removeFirst() else { break }
            received += samples
            messages += outbox.confirm()
        }
        #expect(received == preRoll)
    }

    @Test func aStalledNetworkKeepsTheNewestSecondAtMost() {
        var outbox = MonitorAudioOutbox()
        var sent: [Int] = []
        for index in 0..<50 { sent += Self.indexes(outbox.add(Self.chunk(index))) }
        #expect(sent == Array(0..<5), "half a second on its way, then nothing until it is confirmed")
        for _ in 0..<5 { sent += Self.indexes(outbox.confirm()) }
        #expect(sent == Array(0..<5) + Array(45..<50), "the oldest was dropped, the newest kept")
    }

    @Test func surplusConfirmationsAreHarmless() {
        var outbox = MonitorAudioOutbox()
        #expect(outbox.confirm().isEmpty)
        #expect(outbox.add([]).isEmpty)
        #expect(outbox.add([1]) == [.audio([1])])
    }
}
