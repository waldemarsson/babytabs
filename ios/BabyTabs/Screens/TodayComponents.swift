import BabyTabsCore
import SwiftUI

// Today's building blocks in direction D (SWF-24/25, `ios/Mockups/BabyTabsMockups/DirectionD.swift`):
// a read-only status list (SWF-57), C′'s rail timeline and the glass quick-action
// bar with Room beside it. Each kind keeps its color everywhere.

extension EventKind {
    var symbol: String {
        switch self {
        case .sleep: "moon.zzz"
        case .bottle: "waterbottle"
        // Custom symbols (`Assets.xcassets/*.symbolset`): SF Symbols has no breastfeed or diaper.
        case .breastfeed: "breastfeed"
        case .diaper: "diaper"
        case .vitaminD: "sun.max"
        case .solids: "fork.knife"
        }
    }

    /// The kind's glyph; breastfeed and diaper come from the asset catalog.
    var image: Image {
        self == .breastfeed || self == .diaper ? Image(symbol) : Image(systemName: symbol)
    }

    var tint: Color {
        switch self {
        case .sleep: Theme.Colors.sleep
        case .breastfeed: Theme.Colors.breastfeed
        case .bottle: Theme.Colors.bottle
        case .diaper: Theme.Colors.diaper
        case .vitaminD: Theme.Colors.vitaminD
        case .solids: Theme.Colors.solids
        }
    }

    /// The tinted circle behind a kind's icon.
    var badge: Color { tint.opacity(0.16) }
}

// MARK: Status list

/// Today's status in one read-only card (SWF-57): a row per kind, what happened last in words on the
/// left, the day's totals on the right. Logging lives in the quick-action bar,
/// and today's sleep in the Sleep card above (SWF-78).
struct StatusList: View {
    let rows: [StatusRow]
    @Environment(\.palette) private var palette

    var body: some View {
        if !rows.isEmpty {
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    if index > 0 { palette.divider.frame(height: 1) }
                    StatusListRow(row: row)
                }
            }
            .background(palette.surfaceAlt)
            .clipShape(.rect(cornerRadius: Theme.Radius.card))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("statusList")
        }
    }
}

/// One kind: the icon, "Fed 45 min ago" over "Bottle, 120 ml", and "2 feeds" over "120 ml, 18 min". A
/// running session fills the row with its kind's color; a late vitamin D dose turns it amber.
private struct StatusListRow: View {
    let row: StatusRow
    @Environment(\.palette) private var palette

    private var tint: Color { row.warning ? palette.warning : palette.tint(row.icon) }
    private var primary: Color {
        row.running ? palette.onFill : row.warning ? palette.warning : palette.textPrimary
    }
    /// `textSecondary` misses 4.5:1 on the late row's amber.
    private var secondary: Color {
        row.running ? palette.onFillSecondary : row.warning ? palette.textPrimary : palette.textSecondary
    }

    var body: some View {
        layouts
            // Read-only, yet it takes its own taps: otherwise the Sleep card's touch area reaches
            // down into the first row and a tap on the status opens the card's sheet.
            .contentShape(.rect)
            .onTapGesture {}
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("status-\(row.kind)")
            .accessibilityHint(row.warning ? Text("Still not given this afternoon.") : Text(verbatim: ""))
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(row.running ? palette.runningFill(row.icon) : row.warning ? palette.warningBg : .clear)
    }

    /// The totals on the right, a long detail wrapping beside them (Swedish); under the status when
    /// that leaves it too little room (large text).
    private var layouts: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                icon
                status.frame(idealWidth: 170, maxWidth: .infinity, alignment: .leading)
                if let total = row.total { lines(total.value, total.meta, alignment: .trailing).fixedSize() }
            }
            HStack(alignment: .top, spacing: 10) {
                icon
                VStack(alignment: .leading, spacing: 4) {
                    status
                    if let total = row.total { lines(total.value, total.meta, alignment: .leading) }
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var icon: some View {
        row.icon.image
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(row.running ? palette.onFill : tint)
            .frame(width: 28, height: 28)
            .background(row.running ? palette.onFill.opacity(0.15) : tint.opacity(0.16), in: .circle)
            .accessibilityHidden(true)
    }

    private var status: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                if row.warning {
                    Image(systemName: "exclamationmark.triangle.fill").font(.caption2).foregroundStyle(
                        palette.warning)
                }
                Text(verbatim: row.title).font(Theme.Fonts.tileValue).foregroundStyle(primary)
            }
            if let detail = row.detail {
                Text(verbatim: detail).font(Theme.Fonts.rowTime).foregroundStyle(secondary)
            }
        }
    }

    private func lines(_ value: String, _ meta: String?, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 1) {
            Text(verbatim: value).font(Theme.Fonts.rowTime.weight(.semibold)).foregroundStyle(primary)
            if let meta { Text(verbatim: meta).font(Theme.Fonts.rowTime).foregroundStyle(secondary) }
        }
        .monospacedDigit()
    }
}

// MARK: Timeline

/// The day's rows, newest first, on C′'s rail: time, the kind's colored dot, what happened (and
/// until when), who logged it. Close sleeps are grouped (tap to expand); sessions crossing
/// midnight say so on their second line.
/// `Equatable` so Today's minute ticks skip it unless a row's text changed; the closures are
/// rebuilt every render but always do the same thing, so they are left out of `==`.
struct TimelineList: View, Equatable {
    let rows: [TimelineRow]
    @Environment(\.palette) private var palette
    /// A running sleep's or breastfeed's row opens its drawer.
    let openRunningSleep: () -> Void
    let openRunningBreastfeed: () -> Void
    /// A completed row opens its edit sheet (vitamin D has none), and long-press offers Delete.
    let openEvent: (String) -> Void
    let deleteEvent: (String) -> Void

    @State private var expanded: Set<String> = []
    @ScaledMetric(relativeTo: .footnote) private var timeWidth: CGFloat = 40

    private static let rowHeight: CGFloat = 38
    private static let dotSize: CGFloat = 24
    private static let spacing: CGFloat = 10

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                if row.parts.isEmpty {
                    eventRow(row, nested: false)
                } else {
                    groupRow(row)
                    if expanded.contains(row.id) {
                        ForEach(row.parts) { eventRow($0, nested: true) }
                    }
                }
            }
        }
        // The rail, from the first dot to the last.
        .background(alignment: .leading) {
            Rectangle()
                .fill((palette.isDim ? UltraDim.amber : .white).opacity(0.12))
                .frame(width: 2)
                .padding(.vertical, Self.rowHeight / 2)
                .padding(.leading, timeWidth + Self.spacing + Self.dotSize / 2 - 1)
                .accessibilityHidden(true)
        }
        // A container, so the rows keep their own identifiers.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("timeline")
    }

    @ViewBuilder
    private func eventRow(_ row: TimelineRow, nested: Bool) -> some View {
        let content = line(row, nested: nested)
        if row.isRunning {
            Button(action: row.kind == .sleep ? openRunningSleep : openRunningBreastfeed) { content }
                .buttonStyle(.plain)
                .accessibilityIdentifier(row.kind == .sleep ? "runningSleepRow" : "runningBreastfeedRow")
        } else if row.kind == .vitaminD {
            content
                .accessibilityElement(children: .combine)
                .contextMenu { deleteButton(row) }
                .accessibilityIdentifier("timelineRow")
        } else {
            Button {
                openEvent(row.id)
            } label: {
                content
            }
            .buttonStyle(.plain)
            .contextMenu { deleteButton(row) }
            .accessibilityIdentifier("timelineRow")
        }
    }

    private func deleteButton(_ row: TimelineRow) -> some View {
        Button("Delete", systemImage: "trash", role: .destructive) { deleteEvent(row.id) }
            .accessibilityIdentifier("deleteRowButton")
    }

    private func groupRow(_ row: TimelineRow) -> some View {
        Button {
            if expanded.remove(row.id) == nil { expanded.insert(row.id) }
        } label: {
            line(row, nested: false)
        }
        .buttonStyle(.plain)
        .accessibilityValue(Text(expanded.contains(row.id) ? "Expanded" : "Collapsed"))
        .accessibilityIdentifier("sleepGroup")
    }

    private func line(_ row: TimelineRow, nested: Bool) -> some View {
        let dot = palette.timelineDot(row.kind, isNight: row.isNight)
        return HStack(spacing: Self.spacing) {
            Text(verbatim: row.time)
                .font(Theme.Fonts.caption)
                .monospacedDigit()
                .foregroundStyle(palette.textSecondary)
                .frame(width: timeWidth, alignment: .trailing)
            row.kind.image
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(dot.icon)
                .frame(width: Self.dotSize, height: Self.dotSize)
                .background(dot.fill, in: .circle)
                // A group's own sleeps: smaller dots, since fainter text would be too dim to read.
                .scaleEffect(nested ? 0.75 : 1)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: row.text)
                    .font(Theme.Fonts.tileValue)
                    .foregroundStyle(palette.textPrimary)
                if let subline = row.subline {
                    Text(verbatim: subline)
                        .font(Theme.Fonts.meta)
                        .foregroundStyle(palette.textSecondary)
                }
            }
            .lineLimit(2)
            Spacer(minLength: 0)
            Group {
                if let initial = row.initial {
                    Text(verbatim: initial)
                        .font(Theme.Fonts.meta.weight(.bold))
                        .foregroundStyle(palette.textSecondary)
                        .background(Circle().fill(palette.surfaceAlt).frame(width: 20, height: 20))
                }
            }
            .frame(width: 20)
        }
        .frame(minHeight: Self.rowHeight)
        .contentShape(.rect)
    }

    nonisolated static func == (lhs: TimelineList, rhs: TimelineList) -> Bool {
        lhs.rows == rhs.rows
    }
}

// MARK: Quick-action bar

/// The docked tray at the bottom of Today: a round button per kind, and Room last (SWF-196). Sleep and vitamin D
/// act in one tap; Feed, Diaper and a running sleep open their sheet. A running kind is filled, with its elapsed
/// time as the label.
struct QuickActionBar: View {
    let kinds: [TrackedKind]
    @Environment(\.palette) private var palette
    let running: RunningSessions
    let vitaminDGiven: Bool
    let pending: TodayStore.TileAction?
    let room: RoomButton
    /// The running kinds' labels.
    let elapsed: [TrackedKind: String]
    let action: (TrackedKind) -> Void
    /// The Sleep button's long-press menu (SWF-68), also offered as VoiceOver actions.
    let sleepMenu: (SleepMenuItem) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(kinds, id: \.self) { button($0) }
            room
        }
        // Like a tab bar, the labels stop growing where five no longer fit side by side.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 12)
        .padding(.top, 12)
        .padding(.bottom, 4)
        .background { TrayBackground() }
    }

    private func button(_ kind: TrackedKind) -> some View {
        let mark = TodayRules.quickActionMark(kind, running: running, vitaminDGiven: vitaminDGiven)
        let live = mark == .running
        let done = mark == .givenToday
        let (image, eventKind, name, id): (Image, EventKind, LocalizedStringKey, String) =
            switch kind {
            case .sleep: (Image(systemName: live ? "moon.fill" : "moon"), .sleep, live ? "Asleep" : "Sleep", "sleep")
            case .feed: (Image("feed"), .breastfeed, "Feed", "feed")
            case .diaper: (EventKind.diaper.image, .diaper, "Diaper", "diaper")
            case .vitaminD:
                (done ? Image(systemName: "checkmark") : EventKind.vitaminD.image, .vitaminD, "Vitamin D", "vitaminD")
            }
        let tint = palette.tint(eventKind)
        let busy = kind == .sleep && pending == .sleep || kind == .vitaminD && pending == .vitaminD
        return Button {
            action(kind)
        } label: {
            // Given vitamin D needs no dimmer colors: the system fades a disabled button by half.
            TrayLabel(
                image: image, title: live ? elapsed[kind].map { Text(verbatim: $0) } ?? Text(name) : Text(name),
                iconColor: live ? palette.bg : tint, textColor: live ? palette.trayLive(eventKind) : palette.trayIdle,
                fill: live ? tint : palette.badge(eventKind), ring: live && !palette.isDim ? tint.opacity(0.25) : nil,
                busy: busy
            )
        }
        .buttonStyle(.plain)
        .disabled(busy || done)
        .modifier(
            SleepMenuModifier(items: kind == .sleep ? SleepMenuItem.items(running: running.sleep) : [], pick: sleepMenu)
        )
        .accessibilityLabel(Text(name))
        .accessibilityValue(live ? Text("Running") : done ? Text("Given today") : Text(verbatim: ""))
        .accessibilityIdentifier("quickAction-\(id)")
    }
}

/// Opens Room (SWF-175). Its own view: the sound timer moves every second, and only this follows it, not Today
/// (SWF-113).
struct RoomButton: View {
    @Environment(\.palette) private var palette
    let player: NoisePlayer
    let monitor: BabyMonitor
    let format: TodayFormat
    let open: () -> Void

    var body: some View {
        let status = RoomStatus(player: player, monitor: monitor)
        let litIcon = palette.isDim ? palette.textPrimary : palette.onSleepCard
        Button(action: open) {
            TrayLabel(
                image: Image("crib"), title: Text(verbatim: format.roomLabel(status)),
                iconColor: status.isLit ? litIcon : palette.trayIdle,
                textColor: status.isLit ? palette.trayLive(.sleep) : palette.trayIdle,
                fill: status.isLit ? palette.sleepCard : palette.surfaceNested,
                outline: status.isLit ? palette.tint(.sleep) : nil,
                dot: status.trouble.map { $0 == .reconnecting ? palette.warning : palette.danger }
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Room"))
        .accessibilityValue(Text(verbatim: format.roomValue(player: player, monitor: monitor)))
        .accessibilityIdentifier("roomButton")
    }
}

/// A round button's icon over its label, in one of the tray's equal slots; the whole slot takes the tap.
private struct TrayLabel: View {
    @Environment(\.palette) private var palette
    let image: Image
    let title: Text
    let iconColor: Color
    let textColor: Color
    let fill: Color
    var outline: Color?
    /// Around a running circle.
    var ring: Color?
    /// Room's trouble dot.
    var dot: Color?
    var busy = false

    static let circle: CGFloat = 50

    var body: some View {
        VStack(spacing: 4) {
            Group {
                if busy {
                    ProgressView().tint(iconColor)
                } else {
                    image.font(.system(size: 21, weight: .medium)).foregroundStyle(iconColor)
                }
            }
            .frame(width: Self.circle, height: Self.circle)
            .background(fill, in: .circle)
            .background {
                if let ring { Circle().fill(ring).padding(-4) }
            }
            .overlay {
                if let outline { Circle().strokeBorder(outline, lineWidth: palette.isDim ? 1.5 : 1) }
            }
            .overlay(alignment: .topTrailing) {
                if let dot {
                    Circle()
                        .fill(dot)
                        .frame(width: 12, height: 12)
                        .overlay { Circle().strokeBorder(palette.surface, lineWidth: 1.5) }
                }
            }
            title
                .font(Theme.Fonts.meta.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(textColor)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 2)
        }
        // The cap keeps two or three buttons together; four fill an iPhone 17.
        .frame(maxWidth: 96)
        .contentShape(.rect)
    }
}

/// Flat and opaque to the screen's edges, with a hairline along the top. No shadow at night.
private struct TrayBackground: View {
    @Environment(\.palette) private var palette

    var body: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26)
        shape
            .fill(palette.surface)
            .shadow(color: .black.opacity(palette.isDim ? 0 : 0.35), radius: 12, y: -6)
            // Past the edges, so only the top line shows.
            .overlay { shape.strokeBorder(palette.divider).padding([.horizontal, .bottom], -1) }
            .ignoresSafeArea(.container, edges: [.horizontal, .bottom])
    }
}

extension Palette {
    /// A running button's label.
    fileprivate func trayLive(_ kind: EventKind) -> Color { isDim ? textPrimary : tint(kind) }

    /// An idle button's label, and Room's icon.
    fileprivate var trayIdle: Color { isDim ? textSecondary : textPrimary }
}

/// The Sleep button's long-press choices: start now or backdated while idle, and a past sleep
/// either way.
enum SleepMenuItem: Hashable {
    case startNow, startedTenMinutesAgo, logPastSleep

    static func items(running: Bool) -> [SleepMenuItem] {
        running ? [.logPastSleep] : [.startNow, .startedTenMinutesAgo, .logPastSleep]
    }

    var title: LocalizedStringKey {
        switch self {
        case .startNow: "Start sleep now"
        case .startedTenMinutesAgo: "Started 10m ago"
        case .logPastSleep: "Log past sleep"
        }
    }

    var symbol: String {
        switch self {
        case .startNow: "moon.zzz"
        case .startedTenMinutesAgo: "gobackward.10"
        case .logPastSleep: "clock.arrow.circlepath"
        }
    }

    var id: String {
        switch self {
        case .startNow: "sleepMenu-startNow"
        case .startedTenMinutesAgo: "sleepMenu-started10m"
        case .logPastSleep: "sleepMenu-logPast"
        }
    }
}

private struct SleepMenuModifier: ViewModifier {
    let items: [SleepMenuItem]
    let pick: (SleepMenuItem) -> Void

    func body(content: Content) -> some View {
        if items.isEmpty {
            content
        } else {
            content
                .contextMenu {
                    ForEach(items, id: \.self) { item in
                        Button {
                            pick(item)
                        } label: {
                            Label(item.title, systemImage: item.symbol)
                        }
                        .accessibilityIdentifier(item.id)
                    }
                }
                .accessibilityActions {
                    ForEach(items, id: \.self) { item in
                        Button(item.title) { pick(item) }
                    }
                }
        }
    }
}
