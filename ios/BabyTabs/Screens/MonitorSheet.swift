import BabyTabsCore
import SwiftUI

/// The baby monitor over Today (SWF-156): the role picker, or the parent station while this iPhone listens.
/// The monitor owns all state; closing the sheet never ends a session.
struct MonitorSheet: View {
    let store: TodayStore
    let format: TodayFormat
    let now: Date

    private var monitor: BabyMonitor { store.session.monitor }

    var body: some View {
        Group {
            if let parent = monitor.parent {
                if case .ended(let reason) = parent.state {
                    EndedView(monitor: monitor, reason: reason, format: format)
                } else {
                    ParentStationView(monitor: monitor, parent: parent, store: store, format: format, now: now)
                }
            } else {
                RolePicker(monitor: monitor, baby: store.selectedBaby, format: format)
            }
        }
        .onDisappear { monitor.sheetClosed() }
    }
}

// MARK: Choosing a role

private struct RolePicker: View {
    @Environment(\.palette) private var palette
    let monitor: BabyMonitor
    /// Whose room this iPhone would listen to as the baby station.
    let baby: Baby?
    let format: TodayFormat
    @State private var isPreparing = false

    private var stations: [StationFinder.Station] {
        monitor.finder?.stations.filter { $0.status != nil || $0.needsUpdate } ?? []
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if isPreparing, let baby {
                BabyStationStart(monitor: monitor, baby: baby) { isPreparing = false }
            } else {
                SheetHeader(
                    image: Image(systemName: "mic"), tint: palette.tint(.sleep), title: "Baby monitor",
                    subtitle: Text("Local Wi-Fi · Your household only"))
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
                if baby != nil {
                    RoleCard(
                        symbol: "mic", tint: palette.tint(.sleep), title: "Leave in nursery as baby station",
                        detail: Text("Monitors the room and sends sound to your partner's iPhone."),
                        id: "becomeBabyStation"
                    ) {
                        isPreparing = true
                    }
                }
                note
            }
        }
        .onChange(of: monitor.isIdle, initial: true) {
            if monitor.isIdle { monitor.startSearching() }
        }
    }

    private var searching: some View {
        RoleCard(
            symbol: "headphones", tint: palette.sage, title: "Listen as parent station",
            detail: Text(
                "Looking for the baby station. Both iPhones need the same Wi-Fi and household, with the baby station started."
            ),
            id: "searchingForStation")
    }

    @ViewBuilder
    private func listen(to station: StationFinder.Station) -> some View {
        if let status = station.status, !station.needsUpdate {
            RoleCard(
                symbol: "headphones", tint: palette.sage, title: "Listen as parent station",
                detail: Text("Stays silent until \(status.babyName) makes a sound, then streams live audio."),
                ready: format.stationReady(status), id: "listenToStation"
            ) {
                monitor.listen(to: station)
            }
        } else {
            RoleCard(
                symbol: "headphones", tint: palette.sage, title: "Listen as parent station",
                detail: Text(
                    "The baby station has another version of BabyTabs. Update BabyTabs on both iPhones."),
                id: "stationNeedsUpdate")
        }
    }

    private var note: some View {
        Label {
            Text(
                "Encrypted on your local Wi-Fi. Works with the screen locked. Sounds are off while this iPhone is the baby station."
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

/// One way to use this iPhone. Without `action` it only informs.
private struct RoleCard: View {
    @Environment(\.palette) private var palette
    let symbol: String
    let tint: Color
    let title: LocalizedStringKey
    let detail: Text
    /// A station that can be listened to right now.
    var ready: String?
    let id: String
    var action: (() -> Void)?

    var body: some View {
        if let action {
            Button(action: action) { card }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier(id)
        } else {
            card
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(id)
        }
    }

    private var card: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 32, height: 32)
                .background(tint.opacity(0.16), in: .rect(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(Theme.Fonts.tileValue).foregroundStyle(palette.textPrimary)
                detail.font(Theme.Fonts.rowTime).foregroundStyle(palette.textSecondary)
                if let ready {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Circle().fill(palette.sage).frame(width: 7, height: 7)
                        Text(verbatim: ready).font(Theme.Fonts.caption.weight(.semibold))
                    }
                    .foregroundStyle(palette.sage)
                    .padding(.top, 3)
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if action != nil {
                Image(systemName: "chevron.right")
                    .font(Theme.Fonts.rowTime.weight(.semibold))
                    .foregroundStyle(palette.textTertiary)
                    .frame(maxHeight: .infinity)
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

/// Before this iPhone stays in the nursery: how to make it last the night.
private struct BabyStationStart: View {
    @Environment(\.palette) private var palette
    let monitor: BabyMonitor
    let baby: Baby
    let back: () -> Void
    @State private var isStarting = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SheetHeader(
                image: Image(systemName: "mic"), tint: palette.tint(.sleep), title: "Baby station",
                subtitle: Text("This iPhone stays in \(baby.name)'s room"))
            VStack(alignment: .leading, spacing: 14) {
                tip("bolt", "Plug in the charger", "Listening all night uses the battery.")
                tip("moon", "Turn on Do Not Disturb", "A call can pause the microphone.")
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.surface, in: .rect(cornerRadius: Theme.Radius.card))
            Text("This helps you listen in. It is not a safety device.")
                .font(Theme.Fonts.note)
                .foregroundStyle(palette.textSecondary)
                .accessibilityIdentifier("monitorSafetyNote")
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
                PendingLabel(title: "Start baby station", pending: isStarting, tint: palette.bg)
            }
            .buttonStyle(PrimaryButtonStyle(tint: palette.tint(.sleep)))
            .disabled(isStarting)
            .accessibilityIdentifier("startBabyStation")
            Button("Back", action: back)
                .buttonStyle(TextActionStyle(tint: palette.textSecondary))
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("monitorBack")
        }
    }

    private func tip(_ symbol: String, _ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: symbol)
                .font(Theme.Fonts.tileValue)
                .foregroundStyle(palette.tint(.sleep))
                .frame(width: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(Theme.Fonts.tileValue).foregroundStyle(palette.textPrimary)
                Text(detail).font(Theme.Fonts.rowTime).foregroundStyle(palette.textSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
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

    @State private var sleep: MonitorSleep

    init(monitor: BabyMonitor, parent: ParentStation, store: TodayStore, format: TodayFormat, now: Date) {
        self.monitor = monitor
        self.parent = parent
        self.store = store
        self.format = format
        self.now = now
        _sleep = State(initialValue: MonitorSleep(session: store.session, babyId: parent.babyId))
    }

    var body: some View {
        let condition = parent.condition
        VStack(alignment: .leading, spacing: 13) {
            SheetHeader(
                image: Image(systemName: "headphones"), tint: palette.tint(.sleep), title: "Parent station",
                subtitle: Text(verbatim: format.monitorConnection(condition, battery: parent.station.battery)),
                subtitleId: "monitorConnection")
            status(condition)
            if parent.isAlarmSounding { dismiss }
            notices
            sensitivity
            HStack(spacing: 10) {
                toggle(
                    "Listen now", symbol: "speaker.wave.2", isOn: parent.listenNow, tint: palette.tint(.sleep),
                    id: "listenNowButton"
                ) {
                    parent.setListenNow(!parent.listenNow)
                }
                toggle(
                    parent.isMuted ? "Alerts muted" : "Mute alerts", symbol: "speaker.slash", isOn: parent.isMuted,
                    tint: palette.warning, id: "muteAlertsButton"
                ) {
                    parent.setMuted(!parent.isMuted)
                }
            }
            if TodayRules.tracks(store.preferences, .sleep) { sleepRow }
            ViewThatFits(in: .horizontal) {
                HStack {
                    Text("Disconnect alarm active (\(Int(MonitorSession.alarmDelay)) s)")
                    Spacer(minLength: 12)
                    Text("Works with screen locked")
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Disconnect alarm active (\(Int(MonitorSession.alarmDelay)) s)")
                    Text("Works with screen locked")
                }
            }
            .font(Theme.Fonts.note)
            .foregroundStyle(palette.textSecondary)
            Button {
                monitor.stop()
            } label: {
                Text("Stop monitoring")
                    .font(Theme.Fonts.button)
                    .foregroundStyle(palette.danger)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(palette.danger.opacity(0.14), in: .capsule)
                    .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("stopMonitoring")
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
                    lastTrigger
                }
                VStack(alignment: .leading, spacing: 2) {
                    headline(condition)
                    lastTrigger
                }
            }
            switch condition {
            case .quiet, .live, .listeningNow:
                RoomLevelMeter(level: parent.level, sensitivity: parent.sensitivity, showsTriggerLabel: true)
                trigger
            case .lost, .reconnecting:
                explanation("You can't hear the room right now. BabyTabs is trying to reconnect.")
            case .microphonePaused: explanation("Open BabyTabs on the iPhone in the nursery to start it again.")
            case .paused: explanation("Listening starts again by itself when a call or alarm ends.")
            case .connecting, .ended: EmptyView()
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surface, in: .rect(cornerRadius: Theme.Radius.card))
    }

    private func headline(_ condition: MonitorCondition) -> some View {
        Text(verbatim: format.monitorHeadline(condition))
            .font(Theme.Fonts.tileValue)
            .foregroundStyle(condition == .lost ? palette.danger : palette.textPrimary)
            .accessibilityIdentifier("monitorState")
    }

    @ViewBuilder
    private var lastTrigger: some View {
        if let at = parent.lastSoundAt {
            Text(verbatim: format.lastTrigger(at, now: now))
                .font(Theme.Fonts.note)
                .foregroundStyle(palette.textSecondary)
                .accessibilityIdentifier("lastTrigger")
        }
    }

    /// What a sound in the room leads to, given the mute.
    private var trigger: some View {
        let isMuted = parent.isMuted && !parent.listenNow
        return HStack {
            Text(
                isMuted
                    ? "Sound from the room is muted. Alarms still sound."
                    : "When triggered: streams live + holds \(Int(MonitorSoundTrigger.hold)) s"
            )
            .foregroundStyle(palette.textPrimary)
            Spacer(minLength: 8)
            Text(isMuted ? "Muted" : "Auto")
                .fontWeight(.semibold)
                .foregroundStyle(isMuted ? palette.warning : palette.tint(.sleep))
        }
        .font(Theme.Fonts.note)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(palette.surfaceNested, in: .rect(cornerRadius: 10))
        .accessibilityElement(children: .combine)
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
                text: Text("The baby station has \(percent)% left. Connect it to a charger."), id: "monitorLowBattery")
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
        if parent.needsUpdate {
            MonitorNotice(
                symbol: "arrow.down.app",
                text: Text("The baby station has another version of BabyTabs. Update BabyTabs on both iPhones."),
                id: "stationNeedsUpdate")
        }
        if parent.isNotificationsDenied {
            MonitorNotice(
                symbol: "bell.slash",
                text: Text("Notifications are off. If BabyTabs is closed, it can't tell you that monitoring stopped."),
                settings: .notifications, id: "monitorNotificationsDenied")
        }
    }

    private var sensitivity: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Sound sensitivity")
                .font(Theme.Fonts.rowTime.weight(.semibold))
                .foregroundStyle(palette.textSecondary)
            Picker(
                "Sound sensitivity",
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
        _ title: LocalizedStringKey, symbol: String, isOn: Bool, tint: Color, id: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                Text(title).multilineTextAlignment(.center)
            }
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
                Image(systemName: "moon.fill")
                    .font(Theme.Fonts.tileValue)
                    .foregroundStyle(palette.tint(.sleep))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    if let start = sleep.running?.startedAt {
                        Text("Asleep · \(format.elapsedSince(start, now: now))")
                            .font(Theme.Fonts.tileValue).foregroundStyle(palette.textPrimary)
                        Text("Started \(TodayFormat.clockTime(start))")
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
                    Text(sleep.running == nil ? "Start sleep" : "End sleep")
                        .font(Theme.Fonts.rowTime.weight(.semibold))
                        .foregroundStyle(palette.tint(.sleep))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(palette.badge(.sleep), in: .capsule)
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

/// The session ended by itself: why, and what to do next.
private struct EndedView: View {
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    let monitor: BabyMonitor
    let reason: ParentStation.EndReason
    let format: TodayFormat

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetHeader(
                image: Image(systemName: "headphones"), tint: palette.tint(.sleep),
                title: LocalizedStringKey(stringLiteral: format.monitorEndTitle(reason)),
                subtitle: Text(verbatim: format.monitorEndReason(reason)), subtitleId: "monitorEndReason")
            // Back to the role picker, which searches again.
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
