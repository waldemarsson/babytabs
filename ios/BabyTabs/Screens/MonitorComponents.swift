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

    private static let spacing: CGFloat = 4
    private static let height: CGFloat = 26

    private var lit: Int { level.map(MonitorLevelScale.litBars) ?? 0 }
    private var isLoud: Bool { level.map { MonitorLevelScale.isAboveLine($0, sensitivity) } ?? false }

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
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Room level"))
        .accessibilityValue(Text(isLoud ? "Above the line" : "Below the line"))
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

/// Today's strip for as long as this iPhone is a parent or baby station, or has a session that ended by itself
/// to explain; opens its screen. It never reads `ParentStation.level`, which would redraw it several times a
/// second (SWF-113).
struct MonitorBanner: View {
    @Environment(\.palette) private var palette
    let monitor: BabyMonitor
    let format: TodayFormat
    let open: () -> Void

    var body: some View {
        // `RootView` says that one, wherever the app ends up.
        if !monitor.lostHousehold, let status = format.monitorStatus(monitor) {
            strip(status, colors: palette.strip(status.tone))
        }
    }

    private var hasLowVolume: Bool {
        monitor.parent.map { $0.hasLowVolume && $0.condition.isListening } ?? false
    }

    private func strip(_ status: MonitorStatus, colors: Palette.Strip) -> some View {
        Button(action: open) {
            HStack(spacing: 12) {
                Image("babymonitor")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(colors.icon)
                    .frame(width: 36, height: 36)
                    .background(colors.badge, in: .circle)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: status.title)
                        .font(Theme.Fonts.tileValue)
                        .foregroundStyle(colors.title)
                    Text(verbatim: status.detail)
                        .font(Theme.Fonts.rowTime)
                        .foregroundStyle(colors.detail)
                    if hasLowVolume {
                        Text("The volume is low. You may not hear the room.")
                            .font(Theme.Fonts.rowTime)
                            .foregroundStyle(colors.warning)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(Theme.Fonts.rowTime.weight(.semibold))
                    .foregroundStyle(colors.detail)
                    .accessibilityHidden(true)
            }
            .padding(12)
            .background(colors.fill, in: .rect(cornerRadius: Theme.Radius.card))
            .overlay {
                if let outline = colors.outline {
                    RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(outline)
                }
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
        let status = format.monitorStatus(monitor)
        Button(action: open) {
            HStack(spacing: 10) {
                Image(systemName: "mic")
                    .font(Theme.Fonts.tileValue)
                    .foregroundStyle(palette.tint(.sleep))
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    (status.map { Text(verbatim: $0.title) } ?? Text("Baby monitor"))
                        .font(Theme.Fonts.secondary.weight(.semibold))
                        .foregroundStyle(palette.textPrimary)
                    (status.map { Text(verbatim: $0.detail) } ?? Text("Listen from another iPhone"))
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
}
