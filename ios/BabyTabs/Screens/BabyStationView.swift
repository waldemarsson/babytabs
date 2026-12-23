import BabyTabsCore
import SwiftUI

/// The iPhone in the nursery (SWF-156). Always Ultra-Dim, whatever the rest of the app shows. Closing it
/// keeps the station running; only Stop ends it.
struct BabyStationView: View {
    let monitor: BabyMonitor
    let station: BabyStation
    let session: AppSession
    let format: TodayFormat
    let now: Date
    let close: () -> Void

    @State private var sleep: MonitorSleep
    private let palette = Palette.ultraDim

    init(
        monitor: BabyMonitor, station: BabyStation, session: AppSession, format: TodayFormat, now: Date,
        close: @escaping () -> Void
    ) {
        self.monitor = monitor
        self.station = station
        self.session = session
        self.format = format
        self.now = now
        self.close = close
        _sleep = State(initialValue: MonitorSleep(session: session, babyId: station.babyId))
    }

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 16) {
                    top
                    Spacer(minLength: 12)
                    status
                    room
                    details
                    Spacer(minLength: 12)
                    Text("You can lock the screen, or place the iPhone face down away from the crib.")
                        .font(Theme.Fonts.note)
                        .foregroundStyle(palette.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, Theme.Spacing.screenHorizontal)
                .padding(.vertical, 8)
                .frame(minHeight: geometry.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .safeAreaInset(edge: .bottom) { stop }
        .background(palette.bg)
        .environment(\.palette, palette)
        .onChange(of: session.syncGeneration) { sleep.reload() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("babyStationScreen")
    }

    private var top: some View {
        HStack(spacing: 12) {
            HStack(spacing: 7) {
                Circle()
                    .fill(station.hasListener ? palette.textPrimary : palette.textTertiary)
                    .frame(width: 7, height: 7)
                Text(station.hasListener ? "Parent connected" : "Waiting for the parent station")
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(palette.textPrimary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(palette.surfaceNested, in: .capsule)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("stationConnection")
            Spacer(minLength: 0)
            Text(verbatim: station.babyName)
                .font(Theme.Fonts.caption)
                .foregroundStyle(palette.textSecondary)
                .lineLimit(1)
            Button(action: close) {
                Image(systemName: "chevron.down")
                    .font(Theme.Fonts.tileValue)
                    .foregroundStyle(palette.textSecondary)
                    .frame(width: 44, height: 44)
                    .background(palette.surface, in: .circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Back to Today"))
            .accessibilityIdentifier("closeBabyStation")
        }
    }

    private var status: some View {
        VStack(spacing: 14) {
            Image(systemName: station.isMicrophonePaused ? "mic.slash" : "mic")
                .font(.system(size: 36))
                .foregroundStyle(palette.textSecondary)
                .frame(width: 100, height: 100)
                .background(palette.surface, in: .circle)
                .overlay { Circle().strokeBorder(palette.textTertiary) }
                .accessibilityHidden(true)
            VStack(spacing: 6) {
                Text(title)
                    .font(Theme.Fonts.hero)
                    .foregroundStyle(palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("stationState")
                Text(detail)
                    .font(Theme.Fonts.row)
                    .foregroundStyle(palette.textSecondary)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            if station.isNetworkDenied {
                MonitorNotice(
                    symbol: "wifi.exclamationmark",
                    text: Text("BabyTabs needs Local Network access so the other iPhone can find this one."),
                    settings: .app, id: "stationNetworkDenied")
            }
        }
    }

    private var title: LocalizedStringKey {
        if !station.isRunning { return "Starting the baby station" }
        return station.isMicrophonePaused ? "The microphone is paused" : "Baby station active"
    }

    private var detail: LocalizedStringKey {
        if !station.isRunning { return "The other iPhone can't find it yet." }
        if station.isMicrophonePaused { return "Keep BabyTabs open. It starts again when iOS allows it." }
        if station.isSending { return "Sending sound to the parent station." }
        return station.hasListener
            ? "Room is quiet. Audio sends automatically when sound passes the threshold."
            : "Ready. On the other iPhone, open Baby monitor and choose to listen."
    }

    private var room: some View {
        VStack(spacing: 8) {
            row(
                "Room level",
                format.stationRoom(
                    isLoud: MonitorLevelScale.isAboveTrigger(station.level, station.sensitivity),
                    sensitivity: station.sensitivity))
            RoomLevelMeter(level: station.level, sensitivity: station.sensitivity)
        }
        .modifier(StationCard())
    }

    private var details: some View {
        VStack(spacing: 10) {
            if let start = sleep.running?.startedAt { row("Asleep", format.elapsedSince(start, now: now)) }
            row("Battery", format.stationBattery(station.battery))
        }
        .modifier(StationCard())
    }

    private func row(_ title: LocalizedStringKey, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
            Spacer(minLength: 12)
            Text(verbatim: value).monospacedDigit().multilineTextAlignment(.trailing)
        }
        .font(Theme.Fonts.rowTime)
        .foregroundStyle(palette.textSecondary)
        .accessibilityElement(children: .combine)
    }

    private var stop: some View {
        Button {
            monitor.stop()
        } label: {
            Text("Stop baby station")
                .font(Theme.Fonts.button)
                .foregroundStyle(palette.textPrimary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(palette.surface, in: .capsule)
                .overlay { Capsule().strokeBorder(palette.textSecondary) }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, Theme.Spacing.screenHorizontal)
        .padding(.vertical, 12)
        .background(palette.bg)
        .accessibilityIdentifier("stopBabyStation")
    }
}

private struct StationCard: ViewModifier {
    @Environment(\.palette) private var palette

    func body(content: Content) -> some View {
        content
            .padding(14)
            .background(palette.surface, in: .rect(cornerRadius: Theme.Radius.card))
    }
}
