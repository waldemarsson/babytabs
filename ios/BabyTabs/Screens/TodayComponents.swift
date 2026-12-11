import BabyTabsCore
import SwiftUI

// Today's building blocks in direction D (SWF-24/25, `ios/Mockups/BabyTabsMockups/DirectionD.swift`):
// a read-only status list (SWF-57), C′'s rail timeline and the glass quick-action
// bar. Each kind keeps its color everywhere.

extension EventKind {
    var symbol: String {
        switch self {
        case .sleep: "moon.zzz"
        case .bottle: "waterbottle"
        // Custom symbols (`Assets.xcassets/*.symbolset`): SF Symbols has no breastfeed or diaper.
        case .breastfeed: "breastfeed"
        case .diaper: "diaper"
        case .vitaminD: "sun.max"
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
        }
    }

    /// The tinted circle behind a kind's icon.
    var badge: Color { tint.opacity(0.16) }
}

// MARK: Status list

/// Today's status in one read-only card (SWF-57): a row per kind, what happened last and when on the
/// left, the day's total in the kind's color on the right. Logging lives in the quick-action bar,
/// and the nap prediction in its own line above (SWF-59).
struct StatusList: View {
    let rows: [StatusRow]
    @Environment(\.palette) private var palette
    /// The running Sleep row opens its sheet (SWF-68); every other row stays read-only.
    var openRunningSleep: () -> Void = {}

    var body: some View {
        if !rows.isEmpty {
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    if index > 0 { palette.divider.frame(height: 1) }
                    StatusListRow(row: row, open: row.kind == .sleep && row.running ? openRunningSleep : nil)
                }
            }
            .background(palette.surfaceAlt)
            .clipShape(.rect(cornerRadius: 16))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("statusList")
        }
    }
}

/// One kind: the icon, "Awake · 1h 20m ago", and "3h 10m" over "3 naps". A running session fills the
/// row with its kind's color; a late vitamin D dose turns it amber.
private struct StatusListRow: View {
    let row: StatusRow
    @Environment(\.palette) private var palette
    /// Only the running Sleep row has one; the others keep their empty tap.
    let open: (() -> Void)?

    private var tint: Color { row.warning ? palette.warning : palette.tint(row.icon) }
    private var primary: Color {
        row.running ? palette.onFill : row.warning ? palette.warning : palette.textPrimary
    }
    private var secondary: Color { row.running ? palette.onFill.opacity(0.7) : palette.textSecondary }

    var body: some View {
        // One line when it fits; else the total stacks on the right, and finally drops under the
        // status (Swedish, large text), so neither is ever clipped.
        HStack(spacing: 6) {
            layouts
            if open != nil {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(secondary)
                    .accessibilityHidden(true)
            }
        }
        // Read-only, yet it takes its own taps: otherwise the prediction line's touch area
        // reaches down into the first row and a tap on the status opens the Sleep plan.
        .contentShape(.rect)
        .onTapGesture { open?() }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(open != nil ? .isButton : [])
        .accessibilityIdentifier("status-\(row.kind)")
        .accessibilityHint(row.warning ? Text("Still not given this afternoon.") : Text(verbatim: ""))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(row.running ? palette.runningFill(row.icon) : row.warning ? palette.warningBg : .clear)
    }

    private var layouts: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                icon
                status.lineLimit(1)
                Spacer(minLength: 8)
                if let total = row.total { inlineTotal(total).lineLimit(1).fixedSize() }
            }
            HStack(spacing: 10) {
                icon
                status.lineLimit(1)
                Spacer(minLength: 8)
                if let total = row.total { stackedTotal(total).fixedSize() }
            }
            HStack(alignment: .top, spacing: 10) {
                icon
                VStack(alignment: .leading, spacing: 1) {
                    status.lineLimit(2)
                    if let total = row.total { inlineTotal(total) }
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var icon: some View {
        Group {
            if row.running && row.kind == .sleep {
                Image(systemName: "moon.fill")
            } else {
                row.icon.image
            }
        }
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(row.running ? palette.onFill : tint)
        .frame(width: 24, height: 24)
        .background(row.running ? palette.onFill.opacity(0.15) : tint.opacity(0.16), in: .circle)
        .accessibilityLabel(Text(kindName))
        .accessibilityHidden(!row.speaksKindName)
    }

    private var kindName: LocalizedStringKey {
        switch row.kind {
        case .sleep: "Sleep"
        case .feed: "Feed"
        case .diaper: "Diaper"
        case .vitaminD: "Vitamin D"
        }
    }

    /// "Awake · 1h 20m ago"; a past day names the kind instead. Truncating cuts the meta first.
    @ViewBuilder
    private var status: some View {
        if let status = row.status {
            HStack(spacing: 4) {
                if row.warning {
                    Image(systemName: "exclamationmark.triangle.fill").font(.caption2).foregroundStyle(
                        palette.warning)
                }
                Text(
                    line(
                        status.value, font: Theme.Fonts.tileValue, color: primary, meta: status.meta,
                        metaColor: secondary))
            }
        } else {
            Text(kindName).font(Theme.Fonts.tileValue).foregroundStyle(primary)
        }
    }

    private func stackedTotal(_ total: TileStatus) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(verbatim: total.value)
                .font(.footnote.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(row.running ? palette.onFill : totalTint)
            if let meta = total.meta {
                Text(verbatim: meta).font(.caption2).foregroundStyle(secondary)
            }
        }
    }

    private func inlineTotal(_ total: TileStatus) -> some View {
        Text(
            line(
                total.value, font: .footnote.weight(.bold), color: row.running ? palette.onFill : totalTint,
                meta: total.meta, metaColor: secondary)
        )
        .monospacedDigit()
    }

    /// The whole day's feeds, whatever the method, in the breastfeed color, as the summary had.
    private var totalTint: Color { row.kind == .feed ? palette.tint(.breastfeed) : palette.tint(row.icon) }

    private func line(_ value: String, font: Font, color: Color, meta: String?, metaColor: Color) -> AttributedString {
        var text = AttributedString(value)
        text.font = font
        text.foregroundColor = color
        if let meta {
            var rest = AttributedString(" · \(meta)")
            rest.font = .footnote
            rest.foregroundColor = metaColor
            text += rest
        }
        return text
    }
}

// MARK: Timeline

/// The day's rows, newest first, on C′'s rail: time, the kind's colored dot, what happened (and
/// until when), who logged it. Close sleeps are grouped (tap to expand); sessions crossing
/// midnight say so on their second line.
struct TimelineList: View {
    let events: [TimelineEvent]
    @Environment(\.palette) private var palette
    /// The Stockholm date the list was fetched for.
    let date: String
    let isToday: Bool
    let format: TodayFormat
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
            ForEach(Array(TodayRules.groupTimelineEvents(events).enumerated()), id: \.offset) { _, item in
                switch item {
                case .event(let event):
                    row(event, nested: false)
                case .sleepGroup(let group):
                    groupRow(group)
                    if expanded.contains(group.id) {
                        ForEach(group.events) { row($0, nested: true) }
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
    private func row(_ event: TimelineEvent, nested: Bool) -> some View {
        let kind = event.detail.kind
        let running = (kind == .sleep || kind == .breastfeed) && event.endedAt == nil
        let content = line(
            time: TodayFormat.clockTime(event.at), kind: kind,
            description: format.eventDescription(
                event.detail, dayMinutes: TodayRules.partialDayMinutes(event, date: date)),
            subline: subline(at: event.at, endedAt: kind == .sleep || kind == .breastfeed ? event.endedAt : nil),
            live: running, initial: event.loggedByInitial
        )
        .opacity(nested ? 0.8 : 1)
        if running {
            Button(action: kind == .sleep ? openRunningSleep : openRunningBreastfeed) { content }
                .buttonStyle(.plain)
                .accessibilityIdentifier(kind == .sleep ? "runningSleepRow" : "runningBreastfeedRow")
        } else if kind == .vitaminD {
            content
                .accessibilityElement(children: .combine)
                .contextMenu { deleteButton(event) }
                .accessibilityIdentifier("timelineRow")
        } else {
            Button {
                openEvent(event.id)
            } label: {
                content
            }
            .buttonStyle(.plain)
            .contextMenu { deleteButton(event) }
            .accessibilityIdentifier("timelineRow")
        }
    }

    private func deleteButton(_ event: TimelineEvent) -> some View {
        Button("Delete", systemImage: "trash", role: .destructive) { deleteEvent(event.id) }
            .accessibilityIdentifier("deleteRowButton")
    }

    private func groupRow(_ group: SleepGroup) -> some View {
        Button {
            if expanded.remove(group.id) == nil { expanded.insert(group.id) }
        } label: {
            line(
                time: TodayFormat.clockTime(group.at), kind: .sleep,
                description: format.sleepGroupDescription(totalMinutes: group.totalMinutes, count: group.events.count),
                subline: subline(at: group.at, endedAt: group.endedAt), live: false, initial: nil
            )
        }
        .buttonStyle(.plain)
        .accessibilityValue(Text(expanded.contains(group.id) ? "Expanded" : "Collapsed"))
        .accessibilityIdentifier("sleepGroup")
    }

    private func line(
        time: String, kind: EventKind, description: String, subline: String?, live: Bool, initial: String?
    ) -> some View {
        HStack(spacing: Self.spacing) {
            Text(verbatim: time)
                .font(.footnote.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(palette.textSecondary)
                .frame(width: timeWidth, alignment: .trailing)
            kind.image
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(palette.bg)
                .frame(width: Self.dotSize, height: Self.dotSize)
                .background(palette.tint(kind), in: .circle)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Text(verbatim: description)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.textPrimary)
                    if live {
                        Text("LIVE")
                            .font(.caption2.weight(.heavy))
                            .foregroundStyle(palette.bg)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(palette.tint(kind), in: .capsule)
                    }
                }
                if let subline {
                    Text(verbatim: subline)
                        .font(.caption2)
                        .foregroundStyle(palette.textSecondary)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            Group {
                if let initial {
                    Text(verbatim: initial)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(palette.textSecondary)
                        .background(Circle().fill(palette.surfaceAlt).frame(width: 20, height: 20))
                }
            }
            .frame(width: 20)
        }
        .frame(minHeight: Self.rowHeight)
        .contentShape(.rect)
    }

    /// "until 15:30", with the midnight markers: "prev. day", "into today" (only when the next day
    /// really is today) or "into next day".
    private func subline(at: Date, endedAt: Date?) -> String? {
        var parts: [String] = []
        if TodayRules.startedBefore(at, date: date) { parts.append(format.previousDayMarker) }
        if let endedAt { parts.append(format.until(endedAt)) }
        if TodayRules.endedAfter(at: at, endedAt: endedAt, date: date) {
            parts.append(isNextDayToday ? format.intoTodayMarker : format.intoNextDayMarker)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var isNextDayToday: Bool {
        (try? AppTimeZone.nextDateString(date)) == AppTimeZone.appDateString(at: Date())
    }
}

// MARK: Quick-action bar

/// C′'s bottom bar as one glass capsule: one button per kind. Sleep and vitamin D act in one tap;
/// the others (and a running sleep) open their sheet. A running kind's glyph sits on a tinted circle.
struct QuickActionBar: View {
    let kinds: [QuickActionKind]
    @Environment(\.palette) private var palette
    let running: RunningSessions
    let vitaminDGiven: Bool
    let pending: TodayStore.TileAction?
    let action: (QuickActionKind) -> Void
    /// The Sleep button's long-press menu (SWF-68), also offered as VoiceOver actions.
    let sleepMenu: (SleepMenuItem) -> Void

    var body: some View {
        let bar = HStack(spacing: 0) {
            ForEach(kinds, id: \.self) { button($0) }
        }
        .padding(.horizontal, 8)
        Group {
            // Ultra-Dim: a flat near-black capsule, no glass at night.
            if palette.isDim {
                bar.background(palette.surface, in: .capsule)
                    .overlay(Capsule().strokeBorder(UltraDim.amber.opacity(0.12)))
            } else {
                GlassEffectContainer { bar.glassEffect(.regular.interactive(), in: .capsule) }
            }
        }
        .padding(.horizontal, kinds.count > 3 ? 36 : 72)
        .padding(.bottom, 4)
    }

    private func button(_ kind: QuickActionKind) -> some View {
        let (eventKind, name, id, busy): (EventKind, LocalizedStringKey, String, Bool) =
            switch kind {
            case .sleep: (.sleep, "Sleep", "sleep", pending == .sleep)
            case .breastfeed: (.breastfeed, "Breastfeed", "breastfeed", false)
            case .bottle: (.bottle, "Bottle", "bottle", false)
            case .diaper: (.diaper, "Diaper", "diaper", false)
            case .vitaminD: (.vitaminD, "Vitamin D", "vitaminD", pending == .vitaminD)
            }
        let mark = TodayRules.quickActionMark(kind, running: running, vitaminDGiven: vitaminDGiven)
        let live = mark == .running
        let done = mark == .givenToday
        return Button {
            action(kind)
        } label: {
            Group {
                if busy {
                    ProgressView().tint(palette.tint(eventKind))
                } else {
                    // A running kind sits on a solid circle in its tint, like the timeline's dots.
                    eventKind.image
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(live ? palette.bg : palette.tint(eventKind).opacity(done ? 0.4 : 1))
                        .frame(width: 36, height: 36)
                        .background(live ? palette.tint(eventKind) : .clear, in: .circle)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 48)
            .overlay(alignment: .topTrailing) {
                if done {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(palette.tint(eventKind))
                        .padding(.top, 8)
                        .padding(.trailing, 10)
                }
            }
            .contentShape(.rect)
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
