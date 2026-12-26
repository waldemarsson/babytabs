import BabyTabsCore
import SwiftUI

// The baby monitor's screens on the Room sheet (SWF-156, SWF-176): the search and the start screen, the parent's,
// and why a session ended.

// MARK: Choosing a role

/// Looks for the household's baby stations; iOS asks about the local network here at the earliest.
struct StationSearch: View {
    @Environment(\.palette) private var palette
    let monitor: BabyMonitor
    let format: TodayFormat
    /// The baby that was tapped in Room; a station found may be with another one.
    let babyName: String
    let back: () -> Void

    private var stations: [StationFinder.Station] {
        monitor.finder?.stations.filter { $0.status != nil || $0.needsUpdate } ?? []
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SheetTitle(title: Text("Listen to \(babyName)"), subtitle: Text("This iPhone stays with you"))
            if monitor.finder?.isDenied == true {
                MonitorNotice(
                    symbol: "wifi.exclamationmark",
                    text: Text("BabyTabs needs Local Network access to find the other iPhone."), settings: .app,
                    id: "monitorNetworkDenied")
            }
            if monitor.problem == .audioUnavailable {
                MonitorNotice(
                    symbol: "speaker.slash",
                    text: Text("Listening couldn't start. End any call, then try again."),
                    id: "monitorAudioUnavailable")
            }
            if stations.isEmpty { searching }
            ForEach(stations) { listen(to: $0) }
            note
            BackToRoom(action: back)
        }
        .onChange(of: monitor.isIdle, initial: true) {
            if monitor.isIdle { monitor.startSearching() }
        }
    }

    private var searching: some View {
        SearchCard(
            title: Text("Looking for the other iPhone"),
            detail: Text(
                "On that iPhone, open Room, choose Leave this iPhone with \(babyName) and start listening. Both need the same Wi-Fi and household."
            )
        )
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("searchingForStation")
    }

    @ViewBuilder
    private func listen(to station: StationFinder.Station) -> some View {
        if let status = station.status, !station.needsUpdate {
            Button {
                monitor.listen(to: station)
            } label: {
                SearchCard(
                    title: Text("\(status.babyName)'s room"), ready: format.stationReady(status.battery),
                    detail: Text("You hear the room when there is a sound"))
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("listenToStation")
        } else {
            OtherVersionNotice()
        }
    }

    private var note: some View {
        Label {
            Text(
                "Encrypted on your own Wi-Fi. Works with the screen locked. Sounds can't play on the iPhone in the room."
            )
        } icon: {
            Image(systemName: "info.circle")
        }
        .font(Theme.Fonts.note)
        .foregroundStyle(palette.textSecondary)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surface, in: .rect(cornerRadius: Theme.Radius.card))
        .accessibilityElement(children: .combine)
    }
}

/// The search, or an iPhone it found, which can be tapped.
private struct SearchCard: View {
    @Environment(\.palette) private var palette
    let title: Text
    /// An iPhone that can be listened to right now: "Ready, 84% battery".
    var ready: String?
    let detail: Text

    var body: some View {
        HStack(spacing: 12) {
            Image("babymonitor")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(palette.sage)
                .frame(width: 36, height: 36)
                .background(palette.sage.opacity(0.16), in: .circle)
            VStack(alignment: .leading, spacing: 3) {
                title.font(Theme.Fonts.tileValue).foregroundStyle(palette.textPrimary)
                if let ready {
                    Text(verbatim: ready)
                        .font(Theme.Fonts.rowTime.weight(.semibold))
                        .foregroundStyle(palette.sage)
                }
                detail.font(Theme.Fonts.rowTime).foregroundStyle(palette.textSecondary)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if ready != nil {
                Image(systemName: "chevron.right")
                    .font(Theme.Fonts.rowTime.weight(.semibold))
                    .foregroundStyle(palette.textTertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(14)
        .background(palette.surface, in: .rect(cornerRadius: Theme.Radius.card))
        .overlay {
            if ready != nil {
                RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(palette.sage.opacity(0.5))
            }
        }
        .contentShape(.rect)
    }
}

private struct OtherVersionNotice: View {
    var body: some View {
        MonitorNotice(
            symbol: "arrow.down.app",
            text: Text("The other iPhone has another version of BabyTabs. Update BabyTabs on both."),
            id: "stationNeedsUpdate")
    }
}

/// Before this iPhone stays in the room: how to make it last the night.
struct BabyStationStart: View {
    @Environment(\.palette) private var palette
    let monitor: BabyMonitor
    let baby: Baby
    let back: () -> Void
    @State private var isStarting = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SheetTitle(
                title: Text("Leave this iPhone with \(baby.name)"),
                subtitle: Text("It sends sound to your partner's iPhone"))
            VStack(alignment: .leading, spacing: 0) {
                tip("Plug in the charger", "Listening all night uses the battery")
                Divider().overlay(palette.divider)
                tip("Turn on Do Not Disturb", "A call can pause the microphone")
                Divider().overlay(palette.divider)
                tip("Keep it away from the crib", "You can lock the screen or put it face down")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 2)
            .background(palette.surface, in: .rect(cornerRadius: Theme.Radius.card))
            if monitor.problem == .microphoneDenied {
                MonitorNotice(
                    symbol: "mic.slash", text: Text("BabyTabs needs the microphone to hear the room."), settings: .app,
                    id: "monitorMicrophoneDenied")
            }
            Button {
                isStarting = true
                Task {
                    await monitor.startStation(babyId: baby.id)
                    isStarting = false
                }
            } label: {
                PendingLabel(title: "Start listening", pending: isStarting, tint: palette.bg)
            }
            .buttonStyle(PrimaryButtonStyle(tint: palette.tint(.sleep)))
            .disabled(isStarting)
            .accessibilityIdentifier("startBabyStation")
            Text("This helps you listen in. It is not a safety device.")
                .font(Theme.Fonts.note)
                .foregroundStyle(palette.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("monitorSafetyNote")
            BackToRoom(action: back)
        }
    }

    private func tip(_ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(Theme.Fonts.tileValue).foregroundStyle(palette.textPrimary)
            Text(detail).font(Theme.Fonts.rowTime).foregroundStyle(palette.textSecondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct BackToRoom: View {
    @Environment(\.palette) private var palette
    let action: () -> Void

    var body: some View {
        Button("Back", action: action)
            .buttonStyle(TextActionStyle(tint: palette.textSecondary))
            .frame(maxWidth: .infinity)
            .accessibilityIdentifier("monitorBack")
    }
}

// MARK: Listening

struct ParentStationView: View {
    @Environment(\.palette) private var palette
    @Environment(\.scenePhase) private var scenePhase
    let monitor: BabyMonitor
    let parent: ParentStation
    let store: TodayStore
    let format: TodayFormat
    let now: Date
    let stop: () -> Void

    @State private var sleep: MonitorSleep

    init(
        monitor: BabyMonitor, parent: ParentStation, store: TodayStore, format: TodayFormat, now: Date,
        stop: @escaping () -> Void
    ) {
        self.monitor = monitor
        self.parent = parent
        self.store = store
        self.format = format
        self.now = now
        self.stop = stop
        _sleep = State(initialValue: MonitorSleep(session: store.session, babyId: parent.babyId))
    }

    var body: some View {
        let condition = parent.condition
        VStack(alignment: .leading, spacing: 13) {
            SheetTitle(
                title: Text("Listening to \(parent.station.babyName)"),
                subtitle: Text(verbatim: format.monitorConnection(condition, battery: parent.station.battery)),
                subtitleId: "monitorConnection")
            status(condition)
            if parent.isAlarmSounding { dismiss }
            notices
            sensitivity
            HStack(spacing: 10) {
                toggle(
                    "Listen now", isOn: parent.listenNow, tint: palette.tint(.sleep), id: "listenNowButton"
                ) {
                    parent.setListenNow(!parent.listenNow)
                }
                toggle(
                    parent.isMuted ? "Muted" : "Mute", isOn: parent.isMuted, tint: palette.warning,
                    id: "muteAlertsButton"
                ) {
                    parent.setMuted(!parent.isMuted)
                }
            }
            if TodayRules.tracks(store.preferences, .sleep) { sleepRow }
            VStack(spacing: 2) {
                Button("Stop monitoring", action: stop)
                    .buttonStyle(StopStyle())
                    .accessibilityIdentifier("stopMonitoring")
                Text("Works with the screen locked. Alarms if the connection is lost.")
                    .font(Theme.Fonts.note)
                    .foregroundStyle(palette.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
        }
        // The level costs both iPhones battery, so it is asked for only while someone can see it.
        .onChange(of: scenePhase == .active, initial: true) { _, isActive in parent.setShowsLevels(isActive) }
        .onDisappear { parent.setShowsLevels(false) }
        .onChange(of: store.session.syncGeneration) { sleep.reload() }
        .sensoryFeedback(.selection, trigger: parent.sensitivity)
        .sensoryFeedback(.selection, trigger: parent.isMuted)
        .sensoryFeedback(.selection, trigger: parent.listenNow)
    }

    private func status(_ condition: MonitorCondition) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    headline(condition)
                    Spacer(minLength: 12)
                    lastSound
                }
                VStack(alignment: .leading, spacing: 2) {
                    headline(condition)
                    lastSound
                }
            }
            switch condition {
            case .quiet, .live:
                RoomLevelMeter(level: parent.level, sensitivity: parent.sensitivity)
                whatIsHeard
            // Everything is heard, whatever the line or the mute.
            case .listeningNow: RoomLevelMeter(level: parent.level, sensitivity: parent.sensitivity)
            case .lost, .reconnecting:
                explanation("You can't hear the room right now. BabyTabs is trying to reconnect.")
            case .microphonePaused: explanation("Open BabyTabs on the iPhone in the room to start it again.")
            case .paused: explanation("Listening starts again by itself when a call or alarm ends.")
            case .connecting, .ended: EmptyView()
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surface, in: .rect(cornerRadius: Theme.Radius.card))
    }

    private func headline(_ condition: MonitorCondition) -> some View {
        Text(verbatim: format.monitorHeadline(condition, babyName: parent.station.babyName))
            .font(Theme.Fonts.tileValue)
            .foregroundStyle(condition.trouble == .notHeard ? palette.danger : palette.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("monitorState")
    }

    @ViewBuilder
    private var lastSound: some View {
        if let at = parent.lastSoundAt {
            Text(verbatim: format.lastSound(at, now: now))
                .font(Theme.Fonts.note)
                .foregroundStyle(palette.textSecondary)
                .accessibilityIdentifier("lastSound")
        }
    }

    /// What a sound in the room leads to, given the mute.
    private var whatIsHeard: some View {
        Text(
            parent.isMuted
                ? "Sound from the room is muted. Alarms still sound." : "You hear the room when it passes the line"
        )
        .font(Theme.Fonts.rowTime)
        .foregroundStyle(palette.textSecondary)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("monitorTrigger")
    }

    private func explanation(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(Theme.Fonts.rowTime)
            .foregroundStyle(palette.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("monitorExplanation")
    }

    private var dismiss: some View {
        Button("Dismiss alarm") { parent.dismissAlarm() }
            .buttonStyle(PrimaryButtonStyle(tint: palette.danger))
            .accessibilityIdentifier("dismissAlarm")
    }

    @ViewBuilder
    private var notices: some View {
        if parent.hasLowBattery, let percent = parent.station.battery.percent {
            MonitorNotice(
                symbol: "battery.25percent",
                text: Text("The iPhone in the room has \(percent)% left. Connect it to a charger."),
                id: "monitorLowBattery")
        }
        if parent.hasLowVolume {
            MonitorNotice(
                symbol: "speaker.wave.1",
                text: Text("The volume on this iPhone is low. Turn it up so you hear the room and any alarm."),
                id: "monitorLowVolume")
        }
        if parent.isNetworkDenied {
            MonitorNotice(
                symbol: "wifi.exclamationmark",
                text: Text("BabyTabs needs Local Network access to find the other iPhone."), settings: .app,
                id: "monitorNetworkDenied")
        }
        if parent.needsUpdate { OtherVersionNotice() }
        if parent.isNotificationsDenied {
            MonitorNotice(
                symbol: "bell.slash",
                text: Text("Notifications are off. If BabyTabs is closed, it can't tell you that monitoring stopped."),
                settings: .notifications, id: "monitorNotificationsDenied")
        }
    }

    private var sensitivity: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Reacts to")
                .font(Theme.Fonts.rowTime.weight(.semibold))
                .foregroundStyle(palette.textSecondary)
            Picker(
                "Reacts to",
                selection: Binding(get: { parent.sensitivity }, set: { parent.setSensitivity($0) })
            ) {
                ForEach(MonitorSensitivity.allCases, id: \.self) {
                    Text(verbatim: format.monitorSensitivity($0)).tag($0)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("monitorSensitivity")
        }
    }

    private func toggle(
        _ title: LocalizedStringKey, isOn: Bool, tint: Color, id: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .multilineTextAlignment(.center)
                .font(Theme.Fonts.tileValue)
                .foregroundStyle(isOn ? palette.bg : palette.textPrimary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 12)
                .padding(.vertical, 12)
                .background(isOn ? tint : palette.surface, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier(id)
    }

    /// For the monitored baby, whichever one Today shows.
    private var sleepRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    if let start = sleep.running?.startedAt {
                        Text("Asleep \(format.elapsedSince(start, now: now))")
                            .font(Theme.Fonts.tileValue).foregroundStyle(palette.textPrimary)
                        Text("Since \(TodayFormat.clockTime(start))")
                            .font(Theme.Fonts.note).foregroundStyle(palette.textSecondary)
                    } else {
                        Text("\(parent.station.babyName) is awake")
                            .font(Theme.Fonts.tileValue).foregroundStyle(palette.textPrimary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("monitorSleepStatus")
                Spacer(minLength: 8)
                Button {
                    Task {
                        await sleep.toggle()
                        await store.refresh()
                    }
                } label: {
                    Text(sleep.running == nil ? "Start sleep" : "Stop sleep")
                        .font(Theme.Fonts.rowTime.weight(.semibold))
                        .foregroundStyle(palette.bg)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(palette.tint(.sleep), in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .disabled(sleep.pending)
                .accessibilityIdentifier("monitorSleepButton")
            }
            ErrorText(error: sleep.error)
        }
        .padding(12)
        .background(palette.surface, in: .rect(cornerRadius: Theme.Radius.card))
    }
}

private struct StopStyle: ButtonStyle {
    @Environment(\.palette) private var palette

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.Fonts.button)
            .foregroundStyle(palette.danger)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(.rect)
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// The session ended by itself: why, and what to do next.
struct EndedView: View {
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    let monitor: BabyMonitor
    let status: MonitorStatus

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetTitle(
                title: Text(verbatim: status.title), subtitle: Text(verbatim: status.detail),
                subtitleId: "monitorEndReason")
            // Back to the search, which starts again.
            Button("Listen again") { monitor.stop() }
                .buttonStyle(PrimaryButtonStyle(tint: palette.tint(.sleep)))
                .accessibilityIdentifier("listenAgain")
            Button("Close") { dismiss() }
                .buttonStyle(TextActionStyle(tint: palette.textSecondary))
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("closeMonitor")
        }
    }
}
