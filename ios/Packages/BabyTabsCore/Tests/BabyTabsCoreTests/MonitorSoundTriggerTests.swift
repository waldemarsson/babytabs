import Foundation
import Testing

@testable import BabyTabsCore

/// SWF-154: when the baby station sends audio.
@Suite struct MonitorSoundTriggerTests {
    private static let rate = MonitorSoundTrigger.sampleRate

    /// A square wave, whose RMS level is exactly `dBFS`.
    private static func sound(_ dBFS: Double, seconds: Double) -> [Float] {
        let amplitude = Float(pow(10, dBFS / 20))
        return (0..<Int((seconds * Double(rate)).rounded())).map { $0 / 20 % 2 == 0 ? amplitude : -amplitude }
    }

    private static func quiet(_ seconds: Double) -> [Float] { sound(-70, seconds: seconds) }

    private static func pcm(_ samples: some Sequence<Float>) -> [Int16] {
        samples.map { Int16(($0 * Float(Int16.max)).rounded()) }
    }

    private static func seconds(_ samples: [Int16]) -> Double { Double(samples.count) / Double(rate) }

    @Test func constantsMatchTheSpec() {
        #expect(MonitorSensitivity.low.thresholdDBFS == -30)
        #expect(MonitorSensitivity.medium.thresholdDBFS == -40)
        #expect(MonitorSensitivity.high.thresholdDBFS == -50)
        #expect(MonitorSoundTrigger.sampleRate == 16_000)
    }

    @Test func triggersAfter300Milliseconds() {
        var trigger = MonitorSoundTrigger(sensitivity: .medium)
        #expect(trigger.process(Self.quiet(2)).isEmpty)
        #expect(trigger.process(Self.sound(-20, seconds: 0.29)).isEmpty)
        #expect(!trigger.process(Self.sound(-20, seconds: 0.01)).isEmpty)
    }

    /// At every alignment to the 10 ms windows.
    @Test(arguments: [0, 1, 80, 159])
    func aShorterClickDoesNotTrigger(offset: Int) {
        var trigger = MonitorSoundTrigger(sensitivity: .medium)
        for _ in 0..<3 {
            let click = [Float](repeating: 0, count: offset) + Self.sound(-1, seconds: 0.28) + Self.quiet(0.5)
            #expect(trigger.process(click).isEmpty)
        }
    }

    @Test func outputIsTheSecondBeforeTheTriggerThroughEightSecondsAfterTheLastSound() {
        var trigger = MonitorSoundTrigger(sensitivity: .medium)
        let input = Self.quiet(3) + Self.sound(-20, seconds: 2) + Self.quiet(12)
        let output = trigger.process(input)
        // Triggered at 3.3 s, so from 2.3 s; the last sound ends at 5 s, so to 13 s.
        let expected = input[Int(2.3 * Double(Self.rate))..<13 * Self.rate]
        #expect(output == Self.pcm(expected))
    }

    @Test func soundDuringTheHoldExtendsIt() {
        var trigger = MonitorSoundTrigger(sensitivity: .medium)
        // Even a cough too short to trigger by itself.
        let input =
            Self.quiet(2) + Self.sound(-20, seconds: 1) + Self.quiet(7) + Self.sound(-20, seconds: 0.1)
            + Self.quiet(12)
        #expect(trigger.process(input) == Self.pcm(input[Int(1.3 * 16_000)..<Int(18.1 * 16_000)]))
    }

    @Test func retriggeringNeverSendsAudioTwice() {
        var trigger = MonitorSoundTrigger(sensitivity: .medium)
        // Closes at 11 s, and new sound triggers at 11.5 s, within the pre-roll.
        let input =
            Self.quiet(2) + Self.sound(-20, seconds: 1) + Self.quiet(8.2) + Self.sound(-20, seconds: 0.5)
            + Self.quiet(10)
        #expect(trigger.process(input) == Self.pcm(input[Int(1.3 * 16_000)..<Int(19.7 * 16_000)]))
    }

    @Test(arguments: [1, 7, 160, 1_024, 4_800])
    func bufferSizeDoesNotMatter(size: Int) {
        let input = Self.quiet(1.5) + Self.sound(-20, seconds: 0.5) + Self.quiet(9)
        var whole = MonitorSoundTrigger(sensitivity: .medium)
        var split = MonitorSoundTrigger(sensitivity: .medium)
        var output: [Int16] = []
        for start in stride(from: 0, to: input.count, by: size) {
            output += split.process(input[start..<min(start + size, input.count)])
        }
        let expected = whole.process(input)
        #expect(!expected.isEmpty)
        #expect(output == expected)
    }

    @Test(arguments: MonitorSensitivity.allCases)
    func eachSensitivityUsesItsThreshold(sensitivity: MonitorSensitivity) {
        var below = MonitorSoundTrigger(sensitivity: sensitivity)
        #expect(below.process(Self.sound(sensitivity.thresholdDBFS - 1, seconds: 2)).isEmpty)
        var above = MonitorSoundTrigger(sensitivity: sensitivity)
        #expect(!above.process(Self.sound(sensitivity.thresholdDBFS + 1, seconds: 2)).isEmpty)
    }

    @Test func sensitivityChangeAppliesToTheNextAudio() {
        var trigger = MonitorSoundTrigger(sensitivity: .low)
        #expect(trigger.process(Self.sound(-45, seconds: 2)).isEmpty)
        trigger.sensitivity = .high
        #expect(!trigger.process(Self.sound(-45, seconds: 0.3)).isEmpty)

        var lowered = MonitorSoundTrigger(sensitivity: .high)
        #expect(lowered.process(Self.sound(-45, seconds: 0.29)).isEmpty)
        lowered.sensitivity = .low
        #expect(lowered.process(Self.sound(-45, seconds: 2)).isEmpty)
    }

    @Test func listenNowSendsAnyLevelUntilTurnedOff() {
        var trigger = MonitorSoundTrigger(sensitivity: .medium)
        #expect(trigger.process(Self.quiet(2)).isEmpty)
        trigger.listenNow = true
        // Live at once: no pre-roll.
        #expect(trigger.process(Self.quiet(30)) == Self.pcm(Self.quiet(30)))
        trigger.listenNow = false
        #expect(trigger.process(Self.quiet(2)).isEmpty)
        let sound = Self.sound(-20, seconds: 0.3)
        #expect(Self.seconds(trigger.process(sound)) == 1, "sound-triggered again, with pre-roll")
    }

    @Test func turningListenNowOffDuringACryKeepsSending() {
        var trigger = MonitorSoundTrigger(sensitivity: .medium, listenNow: true)
        let cry = Self.sound(-20, seconds: 1)
        #expect(trigger.process(cry) == Self.pcm(cry))
        trigger.listenNow = false
        #expect(Self.seconds(trigger.process(Self.quiet(12))) == 8)
    }

    @Test func silenceEmptyAndNonFiniteInputNeverTrigger() {
        var trigger = MonitorSoundTrigger(sensitivity: .high)
        #expect(trigger.process([Float]()).isEmpty)
        #expect(trigger.levelDBFS == -100)
        #expect(trigger.process([Float](repeating: 0, count: 32_000)).isEmpty)
        #expect(trigger.levelDBFS == -100)
        for bad in [Float.nan, .infinity, -.infinity, .signalingNaN] {
            #expect(trigger.process([Float](repeating: bad, count: 32_000)).isEmpty)
            #expect(trigger.levelDBFS == -100)
        }
    }

    @Test func samplesBeyondFullScaleAreClipped() {
        var trigger = MonitorSoundTrigger(sensitivity: .low, listenNow: true)
        let output = trigger.process([Float](repeating: .greatestFiniteMagnitude, count: 160))
        #expect(output == [Int16](repeating: .max, count: 160))
        #expect(trigger.levelDBFS == 0)
    }

    @Test func reportsTheLatestLevel() {
        var trigger = MonitorSoundTrigger(sensitivity: .low)
        _ = trigger.process(Self.sound(-20, seconds: 0.1))
        #expect(trigger.levelDBFS == -20)
        _ = trigger.process(Self.sound(-55, seconds: 0.1))
        #expect(trigger.levelDBFS == -55)
    }

    @Test @MainActor func runsOffTheMainActor() async {
        let count = await Task.detached {
            // Traps if the trigger were bound to the main actor.
            dispatchPrecondition(condition: .notOnQueue(.main))
            var trigger = MonitorSoundTrigger(sensitivity: .medium)
            return trigger.process(Self.sound(-20, seconds: 1)).count
        }.value
        #expect(count == Self.rate)
    }
}
