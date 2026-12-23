import Foundation

/// Paces the baby station's audio so a slow network can't make the parent hear the past (SWF-155): only
/// half a second may be on its way unconfirmed, and what waits beyond a second in total is dropped, oldest first.
public struct MonitorAudioOutbox: Sendable {
    /// The most audio that may be waiting or on its way, in samples.
    public static let limit = MonitorSoundTrigger.sampleRate
    static let window = limit / 2
    static let chunkLength = MonitorSoundTrigger.sampleRate / 10

    private var waiting: [[Int16]] = []
    /// Lengths of the messages sent but not yet confirmed, oldest first.
    private var unconfirmed: [Int] = []

    public init() {}

    /// Takes new audio and returns the `audio` messages to send now.
    public mutating func add(_ samples: [Int16]) -> [MonitorMessage] {
        waiting += stride(from: 0, to: samples.count, by: Self.chunkLength).map {
            Array(samples[$0..<min($0 + Self.chunkLength, samples.count)])
        }
        var total = waiting.reduce(0) { $0 + $1.count } + unconfirmed.reduce(0, +)
        while total > Self.limit, !waiting.isEmpty { total -= waiting.removeFirst().count }
        return sendable()
    }

    /// The parent confirmed the oldest message; returns what may follow it.
    public mutating func confirm() -> [MonitorMessage] {
        if !unconfirmed.isEmpty { unconfirmed.removeFirst() }
        return sendable()
    }

    private mutating func sendable() -> [MonitorMessage] {
        var messages: [MonitorMessage] = []
        while let next = waiting.first, unconfirmed.reduce(0, +) + next.count <= Self.window {
            unconfirmed.append(next.count)
            messages.append(.audio(waiting.removeFirst()))
        }
        return messages
    }
}
