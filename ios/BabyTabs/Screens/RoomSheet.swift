import BabyTabsCore
import SwiftUI

/// Where the Room sheet is.
nonisolated enum RoomStep {
    case room
    /// The parent station, or the search for a baby station until one is chosen.
    case monitor
    /// Before this iPhone becomes the baby station.
    case leave
}

/// Sounds and the baby monitor (SWF-175). One sheet for every step, so going from Room to a search never closes
/// a screen that would stop it. The monitor owns its state; closing the sheet never ends a session.
struct RoomSheet: View {
    let store: TodayStore
    let format: TodayFormat
    let now: Date
    @Binding var step: RoomStep
    /// Whichever monitor screen fits what this iPhone does.
    let openMonitor: () -> Void

    private var monitor: BabyMonitor { store.session.monitor }

    var body: some View {
        Group {
            switch step {
            case .room:
                RoomView(store: store, format: format, openMonitor: openMonitor) { step = $0 }
            case .monitor:
                if let parent = monitor.parent {
                    if case .ended = parent.state, let status = format.monitorStatus(monitor) {
                        EndedView(monitor: monitor, status: status)
                    } else {
                        ParentStationView(monitor: monitor, parent: parent, store: store, format: format, now: now) {
                            step = .room
                            monitor.stop()
                        }
                    }
                } else {
                    StationSearch(
                        monitor: monitor, format: format, babyName: store.selectedBaby?.name ?? "", back: back)
                }
            case .leave:
                if let baby = store.selectedBaby {
                    BabyStationStart(monitor: monitor, baby: baby, back: back)
                }
            }
        }
        // Closing Room itself keeps an ended session: its screen, which says why, hasn't been open.
        .onDisappear { if step != .room { monitor.screenClosed() } }
    }

    private func back() {
        step = .room
        monitor.screenClosed()
    }
}

private struct RoomView: View {
    @Environment(\.palette) private var palette
    let store: TodayStore
    let format: TodayFormat
    let openMonitor: () -> Void
    let go: (RoomStep) -> Void

    private var monitor: BabyMonitor { store.session.monitor }

    var body: some View {
        let baby = store.selectedBaby?.name ?? ""
        VStack(alignment: .leading, spacing: 10) {
            SheetTitle(title: Text("Room")).padding(.bottom, 4)
            SoundsCard(player: store.session.noise, format: format)
            if monitor.parent != nil || monitor.station != nil {
                MonitorRow(monitor: monitor, format: format, open: openMonitor)
            } else {
                choice("Listen to \(baby)", "This iPhone stays with you", id: "listenToBaby") { go(.monitor) }
                choice(
                    "Leave this iPhone with \(baby)", "It sends sound to your partner's iPhone", id: "leaveWithBaby"
                ) { go(.leave) }
            }
            Text(
                "Keep the volume low (under 50 dB) and the iPhone away from the crib. With a timer, the sound fades out over the last minute."
            )
            .font(Theme.Fonts.note)
            .foregroundStyle(palette.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 4)
            .accessibilityIdentifier("soundSafetyNote")
        }
    }

    private func choice(
        _ title: LocalizedStringKey, _ detail: LocalizedStringKey, id: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(Theme.Fonts.tileValue).foregroundStyle(palette.textPrimary)
                    Text(detail).font(Theme.Fonts.rowTime).foregroundStyle(palette.textSecondary)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(Theme.Fonts.rowTime.weight(.semibold))
                    .foregroundStyle(palette.textTertiary)
                    .accessibilityHidden(true)
            }
            .padding(14)
            .background(palette.surface, in: .rect(cornerRadius: Theme.Radius.card))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier(id)
    }
}
