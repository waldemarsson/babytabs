import Foundation
import Testing

@testable import BabyTabsCore

@Suite struct NoiseSettingsTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func defaultsAreBrownThirtyMinutesQuietAndStopWithSleep() {
        let settings = NoiseSettings(storedType: nil, timerMinutes: nil, volume: nil, stopWithSleep: nil)
        #expect(settings == NoiseSettings(type: .brown, timer: .thirty, volume: 0.4, stopWithSleep: true))
    }

    @Test func storedValuesRoundTrip() {
        let settings = NoiseSettings(storedType: "pink", timerMinutes: 0, volume: 0.75, stopWithSleep: false)
        #expect(settings == NoiseSettings(type: .pink, timer: .off, volume: 0.75, stopWithSleep: false))
    }

    @Test(arguments: [
        ("purple", 45, -0.5, NoiseSettings(volume: 0)),
        ("WHITE", 7, 3, NoiseSettings(volume: 1)),
        ("", -15, .nan, NoiseSettings()),
        ("brown", 60, .infinity, NoiseSettings(timer: .sixty)),
    ])
    func corruptValuesFallBack(type: String, minutes: Int, volume: Double, expected: NoiseSettings) {
        #expect(NoiseSettings(storedType: type, timerMinutes: minutes, volume: volume, stopWithSleep: nil) == expected)
    }

    @Test func gainIsVolumeSquared() {
        #expect(NoiseSettings(volume: 0.5).gain == 0.25)
        #expect(NoiseSettings(volume: 0).gain == 0)
        #expect(NoiseSettings(volume: 1).gain == 1)
    }

    @Test func timerOptionsInPickerOrder() {
        #expect(NoiseTimerOption.allCases.map(\.minutes) == [15, 30, 60, nil])
    }

    @Test(arguments: [NoiseTimerOption.fifteen, .thirty, .sixty])
    func timerEndsAfterItsMinutes(option: NoiseTimerOption) throws {
        let timer = NoiseTimer(option: option, from: now)
        let minutes = try #require(option.minutes)
        #expect(timer.endDate == now.addingTimeInterval(TimeInterval(minutes * 60)))
        #expect(timer.remaining(at: now) == TimeInterval(minutes * 60))
        #expect(timer.remaining(at: now.addingTimeInterval(90)) == TimeInterval(minutes * 60 - 90))
        #expect(!timer.isExpired(at: now.addingTimeInterval(TimeInterval(minutes * 60 - 1))))
        #expect(timer.isExpired(at: now.addingTimeInterval(TimeInterval(minutes * 60))))
        #expect(timer.remaining(at: now.addingTimeInterval(TimeInterval(minutes * 60 + 500))) == 0)
    }

    @Test func offHasNoDeadline() {
        let timer = NoiseTimer(option: .off, from: now)
        #expect(timer.endDate == nil)
        #expect(timer.remaining(at: now) == nil)
        #expect(!timer.isExpired(at: now.addingTimeInterval(86_400)))
        #expect(timer.fadeGain(at: now.addingTimeInterval(86_400)) == 1)
    }

    @Test func fadesOverTheLastMinute() {
        let timer = NoiseTimer(option: .fifteen, from: now)
        let end = now.addingTimeInterval(15 * 60)
        #expect(timer.fadeGain(at: now) == 1)
        #expect(timer.fadeGain(at: end.addingTimeInterval(-60)) == 1)
        #expect(timer.fadeGain(at: end.addingTimeInterval(-30)) == 0.5)
        #expect(timer.fadeGain(at: end) == 0)
        // Monotonic and gentle: no second-to-second drop bigger than 3 %.
        let gains = (0...60).map { timer.fadeGain(at: end.addingTimeInterval(TimeInterval($0 - 60))) }
        #expect(zip(gains, gains.dropFirst()).allSatisfy { $0 >= $1 && $0 - $1 < 0.03 })
    }
}
