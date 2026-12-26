import BabyTabsCore
import Foundation
import Network
import Testing
import UserNotifications

@testable import BabyTabs

/// SWF-155: the parent's iPhone, on a fake clock: alarms, backup notification, reconnecting, calls.
@MainActor
@Suite(.timeLimit(.minutes(1)))
final class ParentStationTests {
    private let clock = TestClock()
    private let network = FakeMonitorNetwork()
    private let audio = FakeMonitorAudio()
    private let center = FakeNotificationCenter()
    private let babyId = UUID()
    private let profile = LocalProfileStore(defaults: UserDefaults(suiteName: "babytabs-parent-\(UUID().uuidString)")!)
    private lazy var notifier = MonitorNotifier(center: center, language: { "en" })
    private lazy var finder = StationFinder(
        network: network, key: MonitorKey(householdId: UUID()), now: { [clock] in clock.time })
    private lazy var parent = ParentStation(
        status: status(), finder: finder, audio: audio, notifier: notifier, profile: profile,
        now: { [clock] in clock.time }, onDucking: { [unowned self] in noiseDucked = $0 })
    private var noiseDucked = false
    private let link = FakeMonitorLink()

    private func status(_ percent: Int? = 80, paused: Bool = false, charging: Bool = false) -> MonitorStationStatus {
        MonitorStationStatus(
            babyId: babyId, babyName: "Elsa", battery: MonitorBattery(percent: percent, isCharging: charging),
            isMicrophonePaused: paused)
    }

    /// Listening to a quiet room.
    private func listening() async throws {
        try parent.start(on: link)
        link.receive(.heartbeat)
        await notifier.settle()
    }

    /// Lets time pass a second at a time; `beats` keeps the station's heartbeat coming.
    private func pass(_ seconds: Int, beats: Bool = false, on link: FakeMonitorLink? = nil) {
        for _ in 0..<seconds {
            clock.time += 1
            if beats { (link ?? self.link).receive(.heartbeat) }
            parent.tick()
        }
    }

    /// The station is found again under a new name and answers the look.
    @discardableResult
    private func reappear(_ name: String = "new", status: MonitorStationStatus? = nil) throws -> FakeMonitorLink {
        network.onBrowse([FakeMonitorNetwork.endpoint(name)])
        let link = try #require(network.links.last)
        link.onEvent(.ready)
        link.receive(.status(status ?? self.status()))
        return link
    }

    private func pending(_ id: String) -> UNNotificationRequest? { center.request(id) }

    private func delay(_ id: String) -> TimeInterval? {
        (pending(id)?.trigger as? UNTimeIntervalNotificationTrigger)?.timeInterval
    }

    // MARK: Listening

    @Test func asksForTheSlotWithItsSettings() async throws {
        profile.setMonitorSensitivity(.high)
        try parent.start(on: link)
        #expect(
            link.sent == [.listen(profile.monitorParentId), .sensitivity(.high), .listenNow(false), .levels(false)])
        #expect(audio.role == .playback)
        #expect(parent.state == .connecting)
        // The station says this to anyone who looks, so it proves nothing yet.
        link.receive(.status(status(55)))
        #expect(parent.state == .connecting)
        link.receive(.heartbeat)
        #expect(parent.state == .quiet && parent.station.battery.percent == 55)
    }

    @Test func aBusyStationEndsWithoutAnAlarm() async throws {
        try parent.start(on: link)
        link.receive(.status(status()), .busy)
        await notifier.settle()
        #expect(parent.state == .ended(.busy))
        #expect(audio.role == nil && !audio.isAlarming)
        #expect(center.pending.isEmpty)
    }

    @Test func soundIsConfirmedPlayedAndDucksOtherAudio() async throws {
        try await listening()
        link.clearSent()
        #expect(!audio.isDucking)
        link.receive(.audio([1, 2, 3]))
        #expect(parent.state == .live && parent.lastSoundAt != nil)
        #expect(audio.played == [[1, 2, 3]] && link.sent == [.audioReceived])
        #expect(audio.isDucking && noiseDucked)
        pass(2, beats: true)
        #expect(parent.state == .quiet)
        #expect(!audio.isDucking && !noiseDucked, "other audio is back while the room is quiet")
    }

    @Test func controlsReachTheStation() async throws {
        try await listening()
        link.clearSent()
        parent.setSensitivity(.low)
        parent.setListenNow(true)
        parent.setShowsLevels(true)
        link.receive(.level(-37))
        #expect(parent.level == -37)
        parent.setShowsLevels(false)
        #expect(parent.level == nil)
        #expect(link.sent == [.sensitivity(.low), .listenNow(true), .levels(true), .levels(false)])
        #expect(LocalProfileStore(defaults: profile.defaults).monitorSensitivity == .low)
        #expect(LocalProfileStore(defaults: profile.defaults).monitorParentId == profile.monitorParentId)
    }

    // MARK: Losing contact (AC5)

    @Test func fifteenSecondsWithoutContactAlarmsUntilReconnected() async throws {
        try await listening()
        pass(20, beats: true)
        pass(3)
        #expect(parent.state == .quiet)
        pass(1)
        #expect(parent.state == .reconnecting)
        pass(10)
        await notifier.settle()
        #expect(!audio.isAlarming && parent.state == .reconnecting && pending(MonitorNotifier.alarmId) == nil)
        pass(1)
        await notifier.settle()
        #expect(audio.isAlarming && parent.state == .lost && parent.alarm == .connectionLost)
        #expect(audio.isDucking)
        #expect(pending(MonitorNotifier.alarmId)?.content.interruptionLevel == .timeSensitive)
        #expect(pending(MonitorNotifier.backupId) == nil, "one notification, not two, for the same thing")
        pass(60)
        #expect(audio.isAlarming, "it repeats for as long as it lasts")

        center.deliver(MonitorNotifier.alarmId)
        let new = try reappear()
        #expect(new.sent.contains(.listen(profile.monitorParentId)), "reconnects by itself")
        #expect(audio.isAlarming, "not over until the station accepts")
        new.receive(.heartbeat)
        await notifier.settle()
        #expect(!audio.isAlarming && parent.alarm == nil && parent.state == .quiet)
        #expect(!center.delivered.contains(MonitorNotifier.alarmId))
        #expect(delay(MonitorNotifier.backupId) != nil, "covered again")
    }

    @Test func dismissingSilencesThisAlarmOnly() async throws {
        try await listening()
        pass(15)
        parent.dismissAlarm()
        await notifier.settle()
        #expect(!audio.isAlarming && parent.state == .lost && parent.alarm == .connectionLost)
        #expect(pending(MonitorNotifier.alarmId) == nil)
        pass(30)
        #expect(!audio.isAlarming)

        try reappear().receive(.heartbeat)
        #expect(parent.state == .quiet)
        pass(15)
        #expect(audio.isAlarming, "the next loss sounds again")
    }

    @Test func aBrokenConnectionIsReplacedBeforeTheAlarm() async throws {
        try await listening()
        pass(4, beats: true)
        link.onEvent(.closed)
        let browsing = network.browsers.count
        #expect(browsing == 1, "looks for the station at once")
        pass(2)
        try reappear("same").receive(.heartbeat)
        pass(5, beats: true, on: network.links.last)
        #expect(!audio.isAlarming && parent.state == .quiet)
        #expect(center.pendingIds.contains(MonitorNotifier.backupId))
    }

    @Test func aSilentConnectionStaysUntilTheStationAcceptsANewOne() async throws {
        try await listening()
        parent.setListenNow(true)
        parent.setShowsLevels(true)
        pass(3)
        #expect(network.browsers.isEmpty)
        pass(1)
        #expect(!link.isClosed && network.browsers.count == 1, "looks without giving up the old connection")
        let new = try reappear(status: status(70, paused: true))
        #expect(
            new.sent == [.listen(profile.monitorParentId), .sensitivity(.medium), .listenNow(true), .levels(true)])
        #expect(!link.isClosed && parent.state == .reconnecting, "an answer isn't contact")
        parent.setListenNow(false)
        #expect(new.sent.last == .listenNow(false), "a change meanwhile reaches it too")

        // The station closes the old connection before its acceptance arrives.
        link.onEvent(.closed)
        #expect(network.browsers.count == 1 && !new.isClosed, "no new search for a connection it replaced")
        new.receive(.heartbeat)
        #expect(parent.state == .quiet && parent.station.battery.percent == 70)
        #expect(parent.station.isMicrophonePaused, "what changed during the gap is known")
        pass(20, beats: true, on: new)
        await notifier.settle()
        #expect(network.browsers.count == 1 && network.browsers[0].isCancelled)
        #expect(parent.alarm == .microphonePaused, "the only alarm: the connection's never came")
    }

    @Test func acceptanceClosesTheOldConnection() async throws {
        try await listening()
        pass(4)
        let new = try reappear()
        new.receive(.heartbeat)
        #expect(link.isClosed && !new.isClosed && parent.state == .quiet)
        pass(20, beats: true, on: new)
        #expect(!audio.isAlarming)
    }

    @Test func theOldConnectionWinsWhenItIsHeardFirst() async throws {
        try await listening()
        pass(5)
        let new = try reappear()
        #expect(!new.isClosed && !new.sent.isEmpty)
        link.receive(.heartbeat)
        #expect(new.isClosed && !link.isClosed && parent.state == .quiet)
        // The station had already moved over, so it closes this one after all.
        link.onEvent(.closed)
        pass(2)
        try reappear().receive(.heartbeat)
        pass(20, beats: true, on: network.links.last)
        #expect(!audio.isAlarming && parent.state == .quiet)
    }

    /// The last address and Bonjour's answer are tried side by side.
    @Test func aRestartedStationIsFoundThoughItsOldAddressIsDead() async throws {
        try await listening()
        pass(4)
        let first = try reappear("first")
        first.receive(.heartbeat)
        let known = network.links.count
        first.onEvent(.closed)
        #expect(network.links.count == known + 1 && network.browsers.count == 2, "both at once")
        network.onBrowse([])
        #expect(!network.links[known].isClosed, "Bonjour not knowing it yet doesn't end the try")
        pass(2)
        let second = try reappear("second")
        #expect(second !== network.links[known] && second.sent.first == .listen(profile.monitorParentId))
        second.receive(.heartbeat)
        #expect(network.links[known].isClosed && parent.state == .quiet)
    }

    @Test func theLastAddressIsEnoughWithoutBonjour() async throws {
        try await listening()
        pass(4)
        try reappear().receive(.heartbeat)
        pass(4, beats: true, on: network.links.last)
        network.links.last?.onEvent(.closed)
        let again = try #require(network.links.last)
        again.onEvent(.ready)
        again.receive(.status(status()))
        #expect(again.sent.first == .listen(profile.monitorParentId))
    }

    @Test func aNewConnectionThatFallsSilentIsTriedAgain() async throws {
        try await listening()
        pass(4)
        let silent = try reappear()
        pass(3)
        #expect(!silent.isClosed)
        pass(1)
        #expect(silent.isClosed && !link.isClosed)
        try reappear().receive(.heartbeat)
        #expect(parent.state == .quiet)
    }

    @Test func attemptsStayTwoSecondsApart() async throws {
        try await listening()
        pass(4)
        try reappear().onEvent(.closed)
        try reappear()
        pass(1)
        #expect(network.links.last?.sent.contains(.listen(profile.monitorParentId)) == false)
        pass(1)
        #expect(network.links.last?.sent.contains(.listen(profile.monitorParentId)) == true)
    }

    enum Ending: CaseIterable { case stop, householdLeft, stationStopped }

    @Test(arguments: Ending.allCases)
    func endingWhileReconnectingEndsEverythingWithoutAnAlarm(ending: Ending) async throws {
        try await listening()
        pass(5)
        let new = try reappear()
        switch ending {
        case .stop: parent.stop()
        case .householdLeft: parent.householdLeft()
        case .stationStopped: new.receive(.stopped)
        }
        pass(30)
        await notifier.settle()
        #expect(link.isClosed && new.isClosed && network.browsers.allSatisfy { $0.isCancelled })
        #expect(!audio.isAlarming && center.pendingIds == (ending == .stop ? [] : [MonitorNotifier.endedId]))
    }

    @Test func reconnectsOnlyToTheSameBaby() async throws {
        try await listening()
        pass(15)
        let other = MonitorStationStatus(
            babyId: UUID(), babyName: "Elsa", battery: MonitorBattery(percent: 80, isCharging: false),
            isMicrophonePaused: false)
        let link = try reappear("other", status: other)
        #expect(!link.sent.contains(.listen(profile.monitorParentId)))
        #expect(parent.state == .lost)
    }

    @Test func busyWhileReconnectingKeepsTheAlarmAndTriesAgain() async throws {
        try await listening()
        pass(15)
        try reappear("a").receive(.busy)
        #expect(audio.isAlarming && parent.state == .lost)
        try reappear("a")
        #expect(network.links.last?.sent.contains(.listen(profile.monitorParentId)) == false, "not in a tight loop")
        pass(2)
        #expect(network.links.last?.sent.contains(.listen(profile.monitorParentId)) == true)
        network.links.last?.receive(.heartbeat)
        #expect(!audio.isAlarming && parent.state == .quiet)
    }

    @Test func aStationThatNowRunsAnotherVersionIsReported() async throws {
        try await listening()
        pass(15)
        network.onBrowse([FakeMonitorNetwork.endpoint("updated")])
        network.links.last?.onEvent(.incompatible)
        #expect(parent.needsUpdate && audio.isAlarming)
    }

    // MARK: Short drops (SWF-179)

    @Test func aStallThatEndsInTimeHealsOnTheSameConnection() async throws {
        try await listening()
        pass(7)
        link.receive(.heartbeat)
        pass(8, beats: true)
        await notifier.settle()
        #expect(!link.isClosed && !audio.isAlarming && parent.state == .quiet)
        #expect(network.browsers.allSatisfy { $0.isCancelled }, "looking stops")
        #expect(pending(MonitorNotifier.alarmId) == nil)
    }

    @Test func aClosedConnectionIsReplacedAsSoonAsTheStationAnswers() async throws {
        try await listening()
        pass(4, beats: true)
        link.onEvent(.closed)
        let new = try reappear()
        #expect(new.sent.first == .listen(profile.monitorParentId), "without waiting for a tick")
    }

    @Test func aLateTickLetsWaitingMessagesInFirst() async throws {
        try await listening()
        pass(3, beats: true)
        clock.time += 20
        parent.tick()
        #expect(!audio.isAlarming && parent.state == .quiet, "messages may be waiting")
        link.receive(.heartbeat)
        pass(1)
        #expect(!audio.isAlarming && parent.state == .quiet)

        clock.time += 20
        parent.tick()
        #expect(!audio.isAlarming)
        clock.time += 20
        parent.tick()
        #expect(audio.isAlarming && parent.state == .lost, "nothing came, however late the next tick is")
    }

    // MARK: Backup notification (AC6)

    @Test func theBackupIsPushedAheadWhileContactLasts() async throws {
        try await listening()
        // Whenever the app dies, the pending backup fires within 30 s of the last contact.
        var scheduledAt = clock.time
        var last = try #require(pending(MonitorNotifier.backupId))
        for _ in 0..<60 {
            pass(1, beats: true)
            await notifier.settle()
            let request = try #require(pending(MonitorNotifier.backupId))
            if request !== last { (last, scheduledAt) = (request, clock.time) }
            let fires = scheduledAt + (try #require(delay(MonitorNotifier.backupId)))
            #expect(fires > clock.time + 10 && fires <= clock.time + 30)
        }
        #expect(last.content.interruptionLevel == .timeSensitive)
        #expect(last.content.title == "Monitoring has stopped")
    }

    /// However contact and the backup's schedule line up, the alarm comes first and the backup then never does.
    @Test(arguments: 1...12)
    func theBackupStaysBehindTheAlarm(seconds: Int) async throws {
        try await listening()
        var scheduledAt = clock.time
        var last = try #require(pending(MonitorNotifier.backupId))
        for _ in 0..<seconds {
            pass(1, beats: true)
            await notifier.settle()
            let request = try #require(pending(MonitorNotifier.backupId))
            if request !== last { (last, scheduledAt) = (request, clock.time) }
        }
        let heardAt = clock.time
        let fires = scheduledAt + (try #require(delay(MonitorNotifier.backupId)))
        #expect(fires <= heardAt + 30, "if the app dies now")
        while !audio.isAlarming, clock.time < heardAt + 30 { pass(1) }
        #expect(clock.time == heardAt + 15 && clock.time < fires)
        await notifier.settle()
        #expect(pending(MonitorNotifier.backupId) == nil)
    }

    @Test func stoppingOnPurposeCancelsEverything() async throws {
        try await listening()
        pass(15)
        parent.stop()
        await notifier.settle()
        #expect(center.pending.isEmpty && audio.role == nil && link.isClosed)
        pass(60)
        await notifier.settle()
        #expect(center.pending.isEmpty && !audio.isAlarming)
    }

    /// Requests reach iOS asynchronously; a stop right after contact must still win.
    @Test func aStopIsNeverOvertakenByTheBackup() async throws {
        try parent.start(on: link)
        link.receive(.heartbeat)
        parent.stop()
        await notifier.settle()
        #expect(center.pending.isEmpty)
    }

    // MARK: Battery and mute (AC7)

    @Test func batteryAlarmsSoundOnceEachAtTwentyAndTen() async throws {
        try await listening()
        parent.setMuted(true)
        for (percent, sounds) in [(21, false), (20, true), (15, false), (10, true), (9, false)] {
            link.receive(.status(status(percent)))
            #expect(audio.isAlarming == sounds, "\(percent)%")
            await notifier.settle()
            if sounds {
                let content = try #require(pending(MonitorNotifier.batteryId)).content
                #expect(content.interruptionLevel == .timeSensitive && content.body.contains("\(percent)%"))
            }
            pass(5, beats: true)
            #expect(!audio.isAlarming, "a warning, not a repeating alarm")
        }
    }

    @Test func muteSilencesTheRoomButNoAlarm() async throws {
        try await listening()
        parent.setMuted(true)
        link.receive(.audio([1]))
        #expect(audio.played.isEmpty && !audio.isDucking)
        parent.setListenNow(true)
        link.receive(.audio([2]))
        #expect(audio.played == [[2]], "Listen now is heard even when muted")
        parent.setListenNow(false)

        link.receive(.status(status(paused: true)))
        pass(8, beats: true)
        #expect(audio.isAlarming && parent.alarm == .microphonePaused)
        link.receive(.status(status()))
        #expect(!audio.isAlarming)
        pass(15)
        #expect(audio.isAlarming && parent.alarm == .connectionLost)
    }

    @Test func aNewCauseSoundsAfterADismissal() async throws {
        try await listening()
        link.receive(.status(status(paused: true)))
        pass(8, beats: true)
        await notifier.settle()
        #expect(pending(MonitorNotifier.alarmId)?.content.title == "The microphone in Elsa's room is paused")
        #expect(pending(MonitorNotifier.backupId) != nil, "contact lasts, so the backup stays")
        parent.dismissAlarm()
        pass(15)
        #expect(audio.isAlarming && parent.alarm == .connectionLost)
    }

    // MARK: Ended by others

    @Test func aStationStoppedOnPurposeGivesOneCalmNotification() async throws {
        try await listening()
        link.receive(.stopped)
        link.onEvent(.closed)
        pass(30)
        await notifier.settle()
        #expect(parent.state == .ended(.stopped) && !audio.isAlarming && audio.role == nil)
        #expect(center.pendingIds == [MonitorNotifier.endedId])
        #expect(pending(MonitorNotifier.endedId)?.content.interruptionLevel == .active)
    }

    // MARK: Calls on the parent's iPhone

    @Test func aCallPausesAndTheBackupCoversIt() async throws {
        try await listening()
        let before = try #require(pending(MonitorNotifier.backupId))
        audio.refuses = true
        audio.onEvent(.interrupted)
        #expect(parent.isPaused)
        pass(40, beats: true)
        await notifier.settle()
        #expect(pending(MonitorNotifier.backupId) === before, "not pushed forward: nobody can hear the room")
        #expect(!audio.isAlarming, "an alarm couldn't be heard either")

        audio.refuses = false
        center.deliver(MonitorNotifier.backupId)
        audio.onEvent(.mayResume)
        await notifier.settle()
        #expect(!parent.isPaused && audio.role == .playback)
        #expect(!center.delivered.contains(MonitorNotifier.backupId))
        #expect(pending(MonitorNotifier.backupId) != nil)
        pass(3, beats: true)
        #expect(parent.state == .quiet && !audio.isAlarming, "a long call isn't a lost connection")
        pass(15)
        #expect(audio.isAlarming)
    }

    @Test func aCallDuringALostConnectionBringsNoBackup() async throws {
        try await listening()
        pass(16)
        #expect(parent.alarm == .connectionLost)
        audio.onEvent(.interrupted)
        audio.onEvent(.mayResume)
        await notifier.settle()
        #expect(audio.isAlarming, "this app is still telling")
        #expect(pending(MonitorNotifier.backupId) == nil, "so nothing may say that monitoring has stopped")
        try reappear().receive(.heartbeat)
        pass(1)
        await notifier.settle()
        #expect(pending(MonitorNotifier.backupId) != nil, "contact brings it back")
    }

    @Test func resumesWithoutBeingTold() async throws {
        try await listening()
        audio.onEvent(.interrupted)
        #expect(parent.isPaused)
        pass(1, beats: true)
        #expect(!parent.isPaused, "tried at once, e.g. when another app took audio from Sounds")

        audio.refuses = true
        audio.onEvent(.interrupted)
        pass(3, beats: true)
        audio.refuses = false
        await parent.becameActive()
        #expect(!parent.isPaused, "and when BabyTabs is opened")
    }

    // MARK: State for the screens

    @Test func reportsLowVolumeAndDeniedNotifications() async throws {
        center.status = .denied
        audio.outputVolume = 0.2
        try await listening()
        pass(1, beats: true)
        #expect(parent.hasLowVolume)
        await eventually("denied notifications unreported") { self.parent.isNotificationsDenied }
        #expect(parent.state == .quiet, "monitoring runs without them")
        pass(15)
        #expect(audio.isAlarming)
        audio.outputVolume = 0.3
        pass(1)
        #expect(!parent.hasLowVolume)
    }

    /// SWF-176: "Since 13:18" is the last contact, so it neither follows messages nor moves while contact is gone.
    @Test func theTimeOfTheLastContactStaysUntilTheNextLoss() async throws {
        try await listening()
        let initial = parent.lostSince
        pass(100, beats: true)
        #expect(parent.lostSince == initial, "following messages would redraw Today every 2 s")
        pass(15)
        #expect(parent.state == .lost)
        let first = parent.lostSince
        // The fake clock moved 15 s past the last contact; the wall clock hardly at all.
        #expect(abs(AppClock.now().timeIntervalSince(first) - 15) < 2)
        pass(60)
        parent.dismissAlarm()
        #expect(parent.condition == .lost(since: first))

        try reappear().receive(.heartbeat)
        #expect(parent.state == .quiet)
        pass(20)
        #expect(parent.state == .lost && parent.lostSince != first, "a new loss has its own time")
    }

    /// The same words as the strip, with the name the monitor carries (SWF-176 D5).
    @Test(arguments: ["en", "sv"])
    func notificationsUseTheStripsWords(language: String) async throws {
        let isSwedish = language == "sv"
        let notifier = MonitorNotifier(center: center, language: { language })
        notifier.contact(at: 0)
        notifier.alarm(.connectionLost, babyName: "Elsa")
        notifier.battery(percent: 14, babyName: "Elsa")
        notifier.ended(byHousehold: false)
        await notifier.settle()
        #expect(
            center.pending.map(\.content.title)
                == (isSwedish
                    ? [
                        "Övervakningen har stoppats", "Ingen kontakt med Elsas rum", "Lågt batteri i Elsas rum",
                        "Babyvakten är avslutad",
                    ]
                    : [
                        "Monitoring has stopped", "Lost contact with Elsa's room", "Low battery in Elsa's room",
                        "The baby monitor has ended",
                    ]))
        #expect(
            center.pending.map(\.content.body)
                == (isSwedish
                    ? [
                        "Du kan inte höra rummet. Öppna BabyTabs för att lyssna igen.",
                        "Du kan inte höra rummet just nu. BabyTabs försöker ansluta igen.",
                        "iPhonen i rummet har 14\u{a0}% kvar. Anslut den till en laddare.",
                        "Den stoppades på iPhonen i rummet",
                    ]
                    : [
                        "You can't hear the room. Open BabyTabs to listen again.",
                        "You can't hear the room right now. BabyTabs is trying to reconnect.",
                        "The iPhone in the room has 14% left. Connect it to a charger.",
                        "It was stopped on the iPhone in the room",
                    ]))
        notifier.alarm(.microphonePaused, babyName: "Elsa")
        await notifier.settle()
        let paused = try #require(center.request(MonitorNotifier.alarmId)?.content)
        #expect(
            paused.title == (isSwedish ? "Mikrofonen i Elsas rum är pausad" : "The microphone in Elsa's room is paused")
        )
        #expect(
            paused.body
                == (isSwedish
                    ? "Öppna BabyTabs på iPhonen i rummet för att starta den igen."
                    : "Open BabyTabs on the iPhone in the room to start it again."))
    }
}
