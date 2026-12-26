import BabyTabsCore
import Foundation
import Network
import SwiftUI
import Testing
import UIKit
import UserNotifications

@testable import BabyTabs

/// SWF-156: what the baby monitor's screens say and ask for.
@MainActor
@Suite(.timeLimit(.minutes(1)))
final class MonitorScreensTests {
    private let clock = TestClock()
    private let network = FakeMonitorNetwork()
    private let audio = FakeMonitorAudio()
    private let env: LocalTestEnv
    private let session: AppSession
    private let baby: Baby
    private let en = TodayFormat(language: "en")
    private let sv = TodayFormat(language: "sv")
    private var window: UIWindow?

    private var monitor: BabyMonitor { session.monitor }

    init() throws {
        env = try LocalTestEnv()
        let noise = NoisePlayer(backend: FakeNoiseBackend(), profile: env.profile, tickInterval: nil, wait: { _ in })
        let center = FakeNotificationCenter()
        session = AppSession(
            store: env.store, profile: env.profile, notifications: center, noise: noise,
            monitor: BabyMonitor(
                network: network, audio: audio, notifications: center, noise: noise, profile: env.profile,
                battery: { MonitorBattery(percent: 62, isCharging: false) }, now: { [clock] in clock.time },
                tickInterval: nil))
        baby = try env.seedBaby(name: "Elsa")
        session.refreshHousehold()
    }

    private func status(_ percent: Int? = 84, paused: Bool = false, charging: Bool = false) -> MonitorStationStatus {
        MonitorStationStatus(
            babyId: baby.id, babyName: "Elsa", battery: MonitorBattery(percent: percent, isCharging: charging),
            isMicrophonePaused: paused)
    }

    private func startParent() throws -> (ParentStation, FakeMonitorLink) {
        monitor.startSearching()
        network.onBrowse([FakeMonitorNetwork.endpoint("station")])
        let link = try #require(network.links.last)
        link.onEvent(.ready)
        link.receive(.status(status()))
        monitor.listen(to: try #require(monitor.finder?.stations.first))
        return (try #require(monitor.parent), link)
    }

    private func pass(_ seconds: Int) {
        for _ in 0..<seconds {
            clock.time += 1
            monitor.tick()
        }
    }

    /// Puts `view` on the test host's screen, as an active app shows it.
    @discardableResult
    private func show(_ view: some View) throws -> UIViewController {
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let host = UIHostingController(rootView: view.environment(\.scenePhase, .active))
        let window = UIWindow(windowScene: scene)
        window.rootViewController = host
        window.makeKeyAndVisible()
        self.window = window
        return host
    }

    @Observable final class Step { var value = RoomStep.room }

    @discardableResult
    private func showRoom(_ store: TodayStore, _ step: RoomStep) throws -> Step {
        let current = Step()
        current.value = step
        try show(
            RoomSheet(
                store: store, format: en, now: .now, step: Binding(get: { current.value }, set: { current.value = $0 }),
                openMonitor: {}))
        return current
    }

    private func clearScreen() {
        window?.rootViewController = UIViewController()
        window?.isHidden = true
        window = nil
    }

    // MARK: One status everywhere

    @Test func theMostUrgentConditionWins() async throws {
        let (parent, link) = try startParent()
        #expect(parent.condition == .connecting)
        link.receive(.heartbeat)
        #expect(parent.condition == .quiet)
        link.receive(.audio([1]))
        #expect(parent.condition == .live)
        parent.setListenNow(true)
        #expect(parent.condition == .listeningNow)
        link.receive(.status(status(paused: true)))
        #expect(parent.condition == .microphonePaused)
        audio.onEvent(.interrupted)
        #expect(parent.condition == .paused)
        audio.onEvent(.mayResume)
        pass(4)
        #expect(parent.condition == .reconnecting && !parent.condition.isListening)
        pass(11)
        #expect(parent.condition == .lost(since: parent.lostSince) && !parent.condition.isListening)
        parent.householdLeft()
        #expect(parent.condition == .ended(.household) && monitor.lostHousehold)
    }

    /// SWF-176 AC2, AC3: every state in both languages, with the battery known, charging and unknown.
    @Test func everyStateOfTheStrip() throws {
        let since = try #require(APIDate.parse("2026-11-20T12:18:00Z"))
        typealias Row = (MonitorCondition, Bool, MonitorStatus.Tone, String, String, String, String)
        let withBattery: [Row] = [
            (.quiet, false, .quiet, "Listening to Freja", "Quiet", "Lyssnar på Freja", "Tyst"),
            (.quiet, true, .quiet, "Listening to Freja", "Quiet, muted", "Lyssnar på Freja", "Tyst, ljudet av"),
            (.live, false, .sound, "Sound in Freja's room", "Playing live", "Ljud i Frejas rum", "Spelar direkt"),
            (.live, true, .sound, "Sound in Freja's room", "Muted", "Ljud i Frejas rum", "Ljudet av"),
            (.listeningNow, false, .sound, "Listening to Freja", "Playing live", "Lyssnar på Freja", "Spelar direkt"),
            (.listeningNow, true, .sound, "Listening to Freja", "Playing live", "Lyssnar på Freja", "Spelar direkt"),
        ]
        let batteries: [(MonitorBattery, String, String)] = [
            (
                MonitorBattery(percent: 84, isCharging: false), ", 84% battery in the room",
                ", 84\u{a0}% batteri i rummet"
            ),
            (
                MonitorBattery(percent: 84, isCharging: true), ", 84% battery in the room, charging",
                ", 84\u{a0}% batteri i rummet, laddar"
            ),
            (MonitorBattery(percent: nil, isCharging: false), "", ""),
        ]
        let withoutBattery: [Row] = [
            (
                .connecting, false, .quiet, "Connecting to Freja's room", "You can't hear the room yet",
                "Ansluter till Frejas rum", "Du hör inte rummet än"
            ),
            (
                .reconnecting, false, .reconnecting, "Reconnecting to Freja's room",
                "You can't hear the room right now",
                "Ansluter igen till Frejas rum", "Du hör inte rummet just nu"
            ),
            (
                .lost(since: since), true, .notHeard, "Lost contact with Freja's room",
                "Since 13:18. Check the other iPhone", "Ingen kontakt med Frejas rum",
                "Sedan 13:18. Kolla den andra iPhonen"
            ),
            (
                .paused, false, .notHeard, "Listening is paused", "Something else is using the sound",
                "Lyssningen är pausad", "Något annat använder ljudet"
            ),
            (
                .microphonePaused, false, .notHeard, "The microphone in Freja's room is paused",
                "Open BabyTabs on the other iPhone", "Mikrofonen i Frejas rum är pausad",
                "Öppna BabyTabs på den andra iPhonen"
            ),
            (
                .ended(.stopped), false, .notHeard, "The baby monitor has ended",
                "It was stopped on the iPhone in the room", "Babyvakten är avslutad",
                "Den stoppades på iPhonen i rummet"
            ),
            (
                .ended(.busy), false, .notHeard, "Another iPhone is already listening", "Stop it there first",
                "En annan iPhone lyssnar redan", "Avsluta där först"
            ),
        ]
        for (battery, english, swedish) in batteries {
            let rows = withBattery.map { ($0.0, $0.1, $0.2, $0.3, $0.4 + english, $0.5, $0.6 + swedish) }
            for (condition, muted, tone, title, detail, titleSv, detailSv) in rows + withoutBattery {
                #expect(
                    en.monitorStatus(condition, babyName: "Freja", battery: battery, muted: muted)
                        == MonitorStatus(tone: tone, title: title, detail: detail))
                #expect(
                    sv.monitorStatus(condition, babyName: "Freja", battery: battery, muted: muted)
                        == MonitorStatus(tone: tone, title: titleSv, detail: detailSv))
                // AC8: red exactly when Room's dot is.
                let room = RoomStatus(isPlaying: false, remaining: nil, condition: condition, station: nil)
                #expect((tone == .notHeard) == (room.trouble == .notHeard), "\(condition)")
                #expect((tone == .reconnecting) == (room.trouble == .reconnecting), "\(condition)")
            }
        }
    }

    @Test func roomsButtonSaysWhatTheStripSays() throws {
        #expect(en.monitorStatus(monitor) == nil, "a strip without a monitor")
        let (parent, link) = try startParent()
        link.receive(.heartbeat)
        parent.setMuted(true)
        #expect(
            en.roomValue(player: session.noise, monitor: monitor)
                == "Listening to Elsa, Quiet, muted, 84% battery in the room")
    }

    @Test func sheetCopy() throws {
        let battery = MonitorBattery(percent: 84, isCharging: false)
        #expect(en.monitorConnection(.quiet, battery: battery) == "Connected, 84% battery in the room")
        #expect(sv.monitorConnection(.quiet, battery: battery) == "Ansluten, 84\u{a0}% batteri i rummet")
        #expect(
            sv.monitorConnection(.reconnecting, battery: battery)
                == "Försöker ansluta igen, 84\u{a0}% batteri i rummet")
        #expect(en.monitorConnection(.ended(.stopped), battery: battery) == "Not connected")
        #expect(en.monitorHeadline(.quiet, babyName: "Elsa") == "Quiet right now")
        #expect(sv.monitorHeadline(.live, babyName: "Elsa") == "Ljud just nu")
        #expect(sv.monitorHeadline(.lost(since: .now), babyName: "Elsa") == "Ingen kontakt med Elsas rum")
        #expect(
            en.stationReady(battery) == "Ready, 84% battery" && sv.stationReady(battery) == "Redo, 84\u{a0}% batteri")
        #expect(en.stationReady(MonitorBattery(percent: nil, isCharging: false)) == "Ready")
        #expect(MonitorSensitivity.allCases.map(en.monitorSensitivity) == ["Loud sounds", "Normal", "Small sounds"])
        #expect(MonitorSensitivity.allCases.map(sv.monitorSensitivity) == ["Höga ljud", "Normalt", "Små ljud"])
        #expect(MonitorSensitivity.allCases.map(\.thresholdDBFS) == [-30, -40, -50])
        #expect(en.stationBattery(battery) == "84%, not charging")
        #expect(sv.stationBattery(MonitorBattery(percent: 84, isCharging: true)) == "84\u{a0}%, laddar")
        #expect(en.stationBattery(MonitorBattery(percent: nil, isCharging: false)) == "Plug in the charger")

        let now = try #require(APIDate.parse("2026-11-20T21:15:00Z"))
        #expect(en.lastSound(now.addingTimeInterval(-18 * 60), now: now) == "Last sound 18 min ago")
        #expect(sv.lastSound(now.addingTimeInterval(-18 * 60), now: now) == "Senaste ljud 18 min sedan")
        #expect(en.lastSound(now.addingTimeInterval(20), now: now) == "Last sound just now")
    }

    /// Lit bars reach past the mark exactly when the station would count the sound.
    @Test(arguments: MonitorSensitivity.allCases)
    func theMarkSitsWhereSoundStartsToCount(sensitivity: MonitorSensitivity) {
        let mark = MonitorLevelScale.position(sensitivity.thresholdDBFS) * Double(MonitorLevelScale.bars)
        #expect(mark == mark.rounded(), "between two bars")
        for level in -100...0 {
            #expect(
                (Double(MonitorLevelScale.litBars(level)) > mark)
                    == MonitorLevelScale.isAboveLine(level, sensitivity))
        }
        #expect(MonitorLevelScale.litBars(-100) == 0 && MonitorLevelScale.litBars(0) == MonitorLevelScale.bars)
    }

    @Test func lowBatteryCountsOnlyWhileNotCharging() throws {
        let (parent, link) = try startParent()
        link.receive(.heartbeat)
        for (status, expected) in [
            (status(21), false), (status(20), true), (status(9, charging: true), false), (status(nil), false),
        ] {
            link.receive(.status(status))
            #expect(parent.hasLowBattery == expected)
        }
    }

    // MARK: On screen

    /// AC2: levels cost both iPhones battery.
    @Test func levelsAreAskedForOnlyWhileTheSheetIsOnScreen() async throws {
        let (parent, link) = try startParent()
        link.receive(.heartbeat)
        #expect(!link.sent.contains(.levels(true)))
        let store = TodayStore(session: session)
        try showRoom(store, .monitor)
        await eventually("the sheet asks for levels") { parent.showsLevels }
        #expect(link.sent.last == .levels(true))
        clearScreen()
        await eventually("closing it ends that") { !parent.showsLevels }
        #expect(link.sent.last == .levels(false) && monitor.parent === parent, "the session carries on")
    }

    /// SWF-175 AC22: iOS asks about the local network when the search starts, not when Room opens.
    @Test func onlyListenSearchesTheNetwork() async throws {
        let store = TodayStore(session: session)
        await store.start()
        let step = try showRoom(store, .room)
        for _ in 0..<20 { await Task.yield() }
        #expect(network.browsers.isEmpty && monitor.isIdle, "Room searched")
        step.value = .leave
        for _ in 0..<20 { await Task.yield() }
        #expect(network.browsers.isEmpty && monitor.isIdle, "the start screen searched")
        step.value = .monitor
        await eventually("Listen searches") { self.network.browsers.count == 1 && self.monitor.finder != nil }
        clearScreen()
        await eventually("closing it ends the search") { self.monitor.isIdle }
    }

    @Test func aSessionThatEndsOnScreenSaysWhy() async throws {
        let (parent, link) = try startParent()
        link.receive(.heartbeat)
        try showRoom(TodayStore(session: session), .monitor)
        await eventually("the parent's screen") { parent.showsLevels }
        link.receive(.stopped)
        await eventually("the reason takes its place") { !parent.showsLevels }
        #expect(monitor.parent === parent)
        clearScreen()
    }

    @Test func closingRoomKeepsAnEndedSessionUntilItIsRead() async throws {
        let (parent, link) = try startParent()
        link.receive(.stopped)
        let store = TodayStore(session: session)
        await store.start()
        try showRoom(store, .room)
        for _ in 0..<20 { await Task.yield() }
        clearScreen()
        // Long enough for the sheet to have gone.
        try await Task.sleep(for: .milliseconds(300))
        #expect(monitor.parent === parent, "closing Room from Sounds hid why the monitor stopped")
        try showRoom(store, .monitor)
        for _ in 0..<20 { await Task.yield() }
        clearScreen()
        await eventually("read and closed") { self.monitor.isIdle }
    }

    /// AC6: from the tap, through Today, to the sheet.
    @Test func aTappedMonitorNotificationOpensTheParentSheet() async throws {
        let (parent, link) = try startParent()
        link.receive(.heartbeat)
        let host = try show(TodayView(session: session))
        let content = UNMutableNotificationContent()
        content.userInfo = [MonitorNotifier.userInfoKey: true]
        let action = try #require(
            ReminderAction(actionIdentifier: UNNotificationDefaultActionIdentifier, content: content))
        #expect(host.presentedViewController == nil && !parent.showsLevels)
        await session.handleReminder(action)
        await eventually("the parent sheet is on screen") { host.presentedViewController != nil && parent.showsLevels }
        clearScreen()
    }

    @Test func aStartedStationCoversTodayAndLeavesWithIt() async throws {
        let host = try show(TodayView(session: session))
        await monitor.startStation(babyId: baby.id)
        await eventually("the station's screen") { host.presentedViewController != nil }
        monitor.stop()
        await eventually("Today again") { host.presentedViewController == nil }
        clearScreen()
    }

    @Test func losingTheHouseholdClosesTheSheetAndKeepsTheReason() async throws {
        let (parent, link) = try startParent()
        link.receive(.heartbeat)
        _ = try env.seedBaby(name: "Rowan")
        session.refreshHousehold()
        await session.start()
        let host = try show(RootView(session: session, language: session.language))
        await session.handleReminder(.openMonitor)
        await eventually("the sheet is up") { parent.showsLevels }
        try await session.removeBaby(id: baby.id)
        #expect(monitor.lostHousehold)
        await eventually("the sheet closes") { host.presentedViewController == nil && !parent.showsLevels }
        #expect(monitor.lostHousehold, "kept until the parent has read it")
        monitor.stop()
        #expect(!monitor.lostHousehold)
        clearScreen()
    }

    // MARK: Sleep for the monitored baby (AC5)

    @Test func startAndEndSleepActOnTheMonitoredBaby() async throws {
        let rowan = try env.seedBaby(name: "Rowan")
        session.openBaby(rowan.id)
        let sleep = MonitorSleep(session: session, babyId: baby.id)
        #expect(sleep.running == nil)
        await sleep.toggle()
        #expect(sleep.running != nil && session.runningSleep(babyId: baby.id) == sleep.running)
        #expect(session.runningSleep(babyId: rowan.id) == nil, "Today's baby is left alone")

        _ = try await session.startSleep(babyId: rowan.id)
        await sleep.toggle()
        #expect(sleep.running == nil && sleep.error == nil && session.runningSleep(babyId: baby.id) == nil)
        #expect(session.runningSleep(babyId: rowan.id) != nil)
    }

    @Test func aSleepStoppedElsewhereIsAnErrorThenCaughtUp() async throws {
        let sleep = MonitorSleep(session: session, babyId: baby.id)
        await sleep.toggle()
        _ = try await session.stopSleep(eventId: try #require(sleep.running?.eventId))
        await sleep.toggle()
        #expect(sleep.error == .sleepAlreadyStopped && sleep.running == nil)
    }

    // MARK: The monitor behind the sheet

    @Test func closingAScreenEndsOnlySearchesAndEndedSessions() throws {
        monitor.startSearching()
        monitor.screenClosed()
        #expect(monitor.isIdle)
        let (parent, link) = try startParent()
        link.receive(.heartbeat)
        monitor.screenClosed()
        #expect(monitor.parent === parent && parent.state == .quiet)
        link.receive(.stopped)
        #expect(monitor.parent === parent, "kept to say why")
        monitor.screenClosed()
        #expect(monitor.isIdle)
    }

    @Test func aRefusedMicrophoneLeavesThePickerSearching() async {
        monitor.startSearching()
        audio.microphoneAllowed = false
        await monitor.startStation(babyId: baby.id)
        #expect(monitor.problem == .microphoneDenied && monitor.station == nil && monitor.finder != nil)
    }

    @Test func theStationShowsWhatItSendsAndHowSensitiveItIs() async {
        await monitor.startStation(babyId: baby.id)
        network.onReady()
        let link = FakeMonitorLink()
        network.onLink(link)
        link.onEvent(.ready)
        audio.hear(0.5, seconds: 1)
        #expect(monitor.station?.isSending == false, "nobody listens")
        #expect(
            en.monitorStatus(monitor)
                == MonitorStatus(
                    tone: .quiet, title: "This iPhone is listening in Elsa's room",
                    detail: "Waiting for your partner's iPhone, 62% battery"))
        link.receive(.listen(UUID()), .sensitivity(.high))
        audio.hear(0.5, seconds: 1)
        #expect(monitor.station?.isSending == true && monitor.station?.sensitivity == .high)
        #expect(
            sv.monitorStatus(monitor)
                == MonitorStatus(
                    tone: .quiet, title: "Den här iPhonen lyssnar i Elsas rum",
                    detail: "Din partner är ansluten, 62\u{a0}% batteri"))
        audio.hear(0, seconds: 9)
        #expect(monitor.station?.isSending == false)
        audio.refuses = true
        audio.onEvent(.interrupted)
        #expect(en.monitorStatus(monitor)?.tone == .notHeard)
        #expect(en.monitorStatus(monitor)?.detail == "The microphone is paused, 62% battery")
        #expect(RoomStatus(player: session.noise, monitor: monitor).trouble == .notHeard)
        network.onAdvertiseFailure(.denied)
        #expect(en.monitorStatus(monitor)?.detail == "The other iPhone can't find it, 62% battery")
    }
}
