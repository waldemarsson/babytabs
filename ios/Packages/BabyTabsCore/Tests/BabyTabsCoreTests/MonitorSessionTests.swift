import Foundation
import Testing

@testable import BabyTabsCore

/// SWF-154: what the parent station shows, and when it alarms.
@Suite struct MonitorSessionTests {
    private static func status(_ percent: Int? = 80, charging: Bool = false, paused: Bool = false) -> MonitorMessage {
        .status(
            MonitorStationStatus(
                babyId: UUID(), babyName: "Elsa", battery: MonitorBattery(percent: percent, isCharging: charging),
                isMicrophonePaused: paused))
    }

    /// Connected at 100 s.
    private static func connected() -> MonitorSession {
        var session = MonitorSession(at: 100)
        _ = session.receive(status(), at: 100)
        return session
    }

    // MARK: State

    @Test func connectsThenFollowsTheSound() {
        var session = MonitorSession(at: 100)
        #expect(session.state == .connecting)
        #expect(session.station == nil)
        _ = session.receive(.hello, at: 101)
        #expect(session.state == .connecting)
        _ = session.receive(Self.status(), at: 101)
        #expect(session.state == .quiet)
        #expect(session.station?.babyName == "Elsa")
        _ = session.receive(.audio([1]), at: 102)
        #expect(session.state == .live)
        session.tick(at: 102.9)
        #expect(session.state == .live)
        session.tick(at: 103)
        #expect(session.state == .quiet)
    }

    // MARK: Connection alarm

    @Test func fifteenSecondsWithoutContactAlarmsUntilContactReturns() {
        var session = Self.connected()
        session.tick(at: 103.9)
        #expect(session.state == .quiet)
        session.tick(at: 104)
        #expect(session.state == .reconnecting)
        session.tick(at: 114.9)
        #expect(session.state == .reconnecting)
        #expect(session.alarm == nil)
        session.tick(at: 115)
        #expect(session.state == .lost)
        #expect(session.alarm == .connectionLost)
        session.tick(at: 500)
        #expect(session.alarm == .connectionLost)
        _ = session.receive(.heartbeat, at: 501)
        #expect(session.state == .quiet)
        #expect(session.alarm == nil)
        session.tick(at: 516)
        #expect(session.alarm == .connectionLost, "a second loss alarms again")
    }

    @Test(arguments: [MonitorMessage.heartbeat, .level(-60), .audio([0]), status()])
    func everyStationMessageCountsAsContact(message: MonitorMessage) {
        var session = Self.connected()
        _ = session.receive(message, at: 107)
        session.tick(at: 121.9)
        #expect(session.alarm == nil)
        session.tick(at: 122)
        #expect(session.alarm == .connectionLost)
    }

    @Test func aStationThatNeverAnswersAlarms() {
        var session = MonitorSession(at: 0)
        session.tick(at: 14)
        #expect(session.state == .connecting, "nothing to reconnect to yet")
        session.tick(at: 15)
        #expect(session.state == .lost)
        #expect(session.alarm == .connectionLost)
    }

    /// Reconnecting to a station that still holds the old connection must not silence the alarm.
    @Test func helloAndBusyWhileReconnectingKeepTheAlarm() {
        var session = Self.connected()
        session.tick(at: 115)
        _ = session.receive(.hello, at: 116)
        _ = session.receive(.busy, at: 116)
        #expect(session.state == .lost)
        #expect(session.alarm == .connectionLost)
    }

    @Test func busyOnTheFirstAttemptEndsWithoutAlarm() {
        var session = MonitorSession(at: 0)
        _ = session.receive(.hello, at: 1)
        _ = session.receive(.busy, at: 1)
        session.tick(at: 60)
        #expect(session.state == .ended(.busy))
        #expect(session.alarm == nil)
    }

    @Test func stoppedOnPurposeEndsWithoutAlarm() {
        var session = Self.connected()
        _ = session.receive(.stopped, at: 101)
        session.tick(at: 1_000)
        #expect(session.state == .ended(.stopped))
        #expect(session.alarm == nil)
        #expect(session.receive(Self.status(5), at: 1_001) == nil)
        #expect(session.state == .ended(.stopped))
    }

    @Test func stoppedWhileThePausedMicrophoneAlarmsSilencesIt() {
        var session = Self.connected()
        for time in stride(from: 101.0, through: 111, by: 2) {
            _ = session.receive(Self.status(paused: true), at: time)
        }
        #expect(session.alarm == .microphonePaused)
        _ = session.receive(.stopped, at: 112)
        #expect(session.alarm == nil)
    }

    // MARK: Microphone alarm

    @Test func aPausedMicrophoneAlarmsAfterEightSeconds() {
        var session = Self.connected()
        _ = session.receive(Self.status(paused: true), at: 102)
        for time in [104.0, 106, 108, 109.9] { _ = session.receive(.heartbeat, at: time) }
        #expect(session.alarm == nil)
        _ = session.receive(Self.status(paused: true), at: 110)
        #expect(session.alarm == .microphonePaused)
        #expect(session.state == .quiet, "still connected")
        _ = session.receive(Self.status(), at: 111)
        #expect(session.alarm == nil)
    }

    @Test func aMicrophoneThatRecoversInTimeNeverAlarms() {
        var session = Self.connected()
        _ = session.receive(Self.status(paused: true), at: 101)
        _ = session.receive(Self.status(), at: 108)
        _ = session.receive(Self.status(paused: true), at: 109)
        _ = session.receive(.heartbeat, at: 116)
        #expect(session.alarm == nil, "each pause counts from its own start")
        _ = session.receive(.heartbeat, at: 117)
        #expect(session.alarm == .microphonePaused)
    }

    // MARK: Clock

    @Test func timeJumpingBackwardsNeitherAlarmsNorHoldsAnAlarmBack() {
        var session = Self.connected()
        session.tick(at: 103)
        session.tick(at: -5_000)
        #expect(session.state == .quiet)
        #expect(session.alarm == nil)
        session.tick(at: -4_988.1)
        #expect(session.alarm == nil)
        session.tick(at: -4_988)
        #expect(session.alarm == .connectionLost)
    }

    // MARK: Battery

    private static func warnings(_ readings: [(Int?, Bool)]) -> [MonitorBatteryWarning?] {
        var session = MonitorSession(at: 0)
        return readings.enumerated().map { index, reading in
            session.receive(status(reading.0, charging: reading.1), at: Double(index))
        }
    }

    @Test func batteryLevels() {
        #expect(MonitorBatteryWarning.allCases.map(\.rawValue) == [20, 10])
    }

    @Test func eachBatteryLevelFiresOnce() {
        let readings = [22, 21, 20, 20, 19, 21, 20, 11, 10, 9, 10, 1].map { (Optional($0), false) }
        #expect(
            Self.warnings(readings) == [nil, nil, .low, nil, nil, nil, nil, nil, .critical, nil, nil, nil])
    }

    @Test func startingAtEightPercentGivesOneAlarm() {
        #expect(Self.warnings([(8, false), (8, false), (7, false)]) == [.critical, nil, nil])
    }

    @Test func chargingAboveALevelRearmsOnlyThatLevel() {
        #expect(
            Self.warnings([(8, false), (9, true), (9, false), (15, true), (15, false), (10, false)])
                == [.critical, nil, nil, nil, nil, .critical])
        #expect(Self.warnings([(20, false), (21, true), (20, false)]) == [.low, nil, .low])
    }

    @Test func noAlarmWhileChargingButOnceUnplugged() {
        #expect(Self.warnings([(8, true), (8, true), (8, false)]) == [nil, nil, .critical])
    }

    /// Charged while out of contact, so no reading ever said "charging".
    @Test func unseenChargingRearms() {
        #expect(Self.warnings([(18, false), (80, false), (20, false)]) == [.low, nil, .low])
    }

    @Test func unknownBatteryNeverAlarms() {
        #expect(
            Self.warnings([(nil, false), (nil, true), (18, false), (nil, false), (18, false)])
                == [nil, nil, .low, nil, nil])
        var session = MonitorSession(at: 0)
        _ = session.receive(Self.status(nil), at: 0)
        #expect(session.station?.battery.percent == nil)
    }

    // MARK: Mute

    @Test func muteStopsSoundTriggeredAudioOnly() {
        var session = Self.connected()
        #expect(!session.isMuted)
        #expect(session.playsAudio)
        session.isMuted = true
        #expect(!session.playsAudio)
        session.listenNow = true
        #expect(session.playsAudio)
        session.listenNow = false
        #expect(!session.playsAudio)

        #expect(session.receive(Self.status(20), at: 101) == .low)
        _ = session.receive(Self.status(20, paused: true), at: 102)
        _ = session.receive(.heartbeat, at: 110)
        #expect(session.alarm == .microphonePaused)
        session.tick(at: 125)
        #expect(session.alarm == .connectionLost)
        #expect(session.isMuted)
        #expect(!MonitorSession(at: 200).isMuted)
    }
}
