import BabyTabsCore
import SwiftUI
import UIKit

// The pieces the baby monitor's screens, Today and the sleep drawer share (SWF-156).

/// The room's level as 12 rising bars, with a mark where sound starts to count.
struct RoomLevelMeter: View {
    @Environment(\.palette) private var palette
    /// dBFS; `nil` until the first one arrives.
    let level: Int?
    let sensitivity: MonitorSensitivity
    var showsTriggerLabel = false

    private static let spacing: CGFloat = 4
    private static let height: CGFloat = 26

    private var lit: Int { level.map(MonitorLevelScale.litBars) ?? 0 }
    private var isLoud: Bool { level.map { MonitorLevelScale.isAboveTrigger($0, sensitivity) } ?? false }

    var body: some View {
        HStack(alignment: .bottom, spacing: Self.spacing) {
            ForEach(0..<MonitorLevelScale.bars, id: \.self) { bar in
                RoundedRectangle(cornerRadius: 2)
                    .fill(bar < lit ? palette.sage : palette.tint(.sleep).opacity(0.25))
                    .frame(height: Self.height * (0.25 + 0.75 * CGFloat(bar) / CGFloat(MonitorLevelScale.bars - 1)))
            }
        }
        .frame(height: Self.height, alignment: .bottom)
        .overlay {
            GeometryReader { geometry in
                // Centered in the gap between the last bar that is too quiet and the first that counts.
                let mark =
                    MonitorLevelScale.position(sensitivity.thresholdDBFS) * (geometry.size.width + Self.spacing)
                    - Self.spacing / 2
                Capsule()
                    .fill(palette.warning)
                    .frame(width: 2, height: Self.height + 8)
                    .position(x: mark, y: Self.height / 2)
                if showsTriggerLabel {
                    Text("Trigger")
                        .font(Theme.Fonts.meta.weight(.semibold))
                        .foregroundStyle(palette.warning)
                        .fixedSize()
                        .position(x: mark, y: -14)
                }
            }
        }
        .padding(.top, showsTriggerLabel ? 26 : 4)
        .padding(.bottom, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Room level"))
        .accessibilityValue(Text(isLoud ? "Above the trigger" : "Below the trigger"))
        .accessibilityIdentifier("roomLevel")
    }
}

/// Something the parent should know or do, with a way there when it is in Settings.
struct MonitorNotice: View {
    enum Settings { case app, notifications }

    @Environment(\.palette) private var palette
    let symbol: String
    let text: Text
    var settings: Settings?
    let id: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol)
                .font(Theme.Fonts.rowTime)
                .foregroundStyle(palette.warning)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                text
                    .font(Theme.Fonts.rowTime)
                    .foregroundStyle(palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier(id)
                if let settings {
                    Button("Open Settings") { open(settings) }
                        .buttonStyle(TextActionStyle(tint: palette.warning))
                        .accessibilityIdentifier("\(id)Settings")
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(palette.warningBg, in: .rect(cornerRadius: Theme.Radius.card))
    }

    private func open(_ settings: Settings) {
        let string =
            switch settings {
            case .app: UIApplication.openSettingsURLString
            case .notifications: UIApplication.openNotificationSettingsURLString
            }
        if let url = URL(string: string) { UIApplication.shared.open(url) }
    }
}

/// Today's banner while this iPhone is a parent or baby station; opens its screen.
struct MonitorBanner: View {
    @Environment(\.palette) private var palette
    let monitor: BabyMonitor
    let format: TodayFormat
    let open: () -> Void

    var body: some View {
        // `RootView` says that one, wherever the app ends up.
        if let parent = monitor.parent, !monitor.lostHousehold {
            let condition = parent.condition
            let reason: ParentStation.EndReason? = if case .ended(let reason) = parent.state { reason } else { nil }
            banner(
                symbol: "headphones",
                title: reason.map { Text(verbatim: format.monitorEndTitle($0)) }
                    ?? Text("Monitoring \(parent.station.babyName)'s room"),
                detail: reason.map(format.monitorEndReason)
                    ?? format.monitorBanner(condition, battery: parent.station.battery, muted: parent.isMuted),
                warning: parent.hasLowVolume && condition != .ended,
                pill: format.monitorPill(condition, muted: parent.isMuted),
                pillTint: condition.isListening ? (parent.isMuted ? palette.warning : palette.sage) : palette.danger)
        } else if let station = monitor.station {
            banner(
                symbol: "mic", title: Text("Baby station in \(station.babyName)'s room"),
                detail: format.stationStatus(station), warning: false, pill: nil, pillTint: palette.sage)
        }
    }

    private func banner(symbol: String, title: Text, detail: String, warning: Bool, pill: String?, pillTint: Color)
        -> some View
    {
        Button(action: open) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(palette.tint(.sleep))
                    .frame(width: 32, height: 32)
                    .background(palette.badge(.sleep), in: .circle)
                VStack(alignment: .leading, spacing: 2) {
                    title
                        .font(Theme.Fonts.tileValue)
                        .foregroundStyle(palette.textPrimary)
                    Text(verbatim: detail)
                        .font(Theme.Fonts.rowTime)
                        .foregroundStyle(palette.textSecondary)
                    if warning {
                        Text("The volume is low. You may not hear the room.")
                            .font(Theme.Fonts.rowTime)
                            .foregroundStyle(palette.warning)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if let pill {
                    Text(verbatim: pill)
                        .font(Theme.Fonts.caption.weight(.semibold))
                        .foregroundStyle(pillTint)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(pillTint.opacity(0.16), in: .capsule)
                }
            }
            .padding(12)
            .background(palette.surfaceAlt, in: .rect(cornerRadius: Theme.Radius.card))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(palette.tint(.sleep).opacity(0.4))
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("monitorBanner")
    }
}

/// The way to the monitor on the running sleep drawer, and on Room while it runs.
struct MonitorRow: View {
    @Environment(\.palette) private var palette
    let monitor: BabyMonitor
    let format: TodayFormat
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 10) {
                Image(systemName: "mic")
                    .font(Theme.Fonts.tileValue)
                    .foregroundStyle(palette.tint(.sleep))
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Baby monitor").font(Theme.Fonts.secondary.weight(.semibold))
                        .foregroundStyle(palette.textPrimary)
                    detail
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(palette.textSecondary)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(Theme.Fonts.rowTime.weight(.semibold))
                    .foregroundStyle(palette.textTertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(palette.surface, in: .rect(cornerRadius: Theme.Radius.card))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("monitorRow")
    }

    private var detail: Text {
        if let parent = monitor.parent {
            Text(
                verbatim: format.monitorBanner(
                    parent.condition, battery: parent.station.battery, muted: parent.isMuted))
        } else if let station = monitor.station {
            Text(verbatim: format.stationStatus(station))
        } else {
            Text("Listen from another iPhone")
        }
    }
}
