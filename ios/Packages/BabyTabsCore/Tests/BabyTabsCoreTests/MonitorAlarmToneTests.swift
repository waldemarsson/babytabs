import Foundation
import Testing

@testable import BabyTabsCore

/// SWF-155: the generated alarm sound.
@Suite struct MonitorAlarmToneTests {
    private static func render(_ seconds: Double, rate: Double = 16_000) -> [Float] {
        var tone = MonitorAlarmTone(sampleRate: rate)
        return (0..<Int(seconds * rate)).map { _ in tone.next(isOn: true) }
    }

    private static func rms(_ samples: some Collection<Float>) -> Float {
        (samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count)).squareRoot()
    }

    @Test(arguments: [16_000.0, 44_100, 48_000])
    func beepsLoudlyThenPauses(rate: Double) {
        let samples = Self.render(MonitorAlarmTone.period, rate: rate)
        func part(_ from: Double, _ to: Double) -> ArraySlice<Float> { samples[Int(from * rate)..<Int(to * rate)] }
        for start in [0, 0.3, 0.6] {
            #expect(Self.rms(part(start, start + 0.2)) > 0.45, "beep at \(start)")
            #expect(Self.rms(part(start + 0.21, start + 0.29)) == 0, "gap after \(start)")
        }
        #expect(Self.rms(part(0.95, 1.45)) == 0)
        #expect(samples.allSatisfy { abs($0) <= 1 })
    }

    @Test func repeatsForAsLongAsItIsOn() {
        let samples = Self.render(3 * MonitorAlarmTone.period)
        let period = Int(MonitorAlarmTone.period * 16_000)
        #expect(Array(samples[..<period]) == Array(samples[period..<(2 * period)]))
        #expect(Array(samples[..<period]) == Array(samples[(2 * period)...]))
    }

    @Test func offIsSilentAndRestartsThePattern() {
        var tone = MonitorAlarmTone(sampleRate: 16_000)
        let first = (0..<5_000).map { _ in tone.next(isOn: true) }
        let off = (0..<100).map { _ in tone.next(isOn: false) }
        #expect(off.allSatisfy { $0 == 0 })
        #expect((0..<5_000).map { _ in tone.next(isOn: true) } == first)
    }
}
