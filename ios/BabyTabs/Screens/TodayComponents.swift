import SwiftUI

// Today's building blocks in direction D (SWF-24/25, `ios/Mockups/BabyTabsMockups/DirectionD.swift`):
// status cards without kind labels, a one-row summary, C′'s rail timeline and the glass quick-action
// bar. Each kind keeps its color everywhere.

extension EventKind {
    var symbol: String {
        switch self {
        case .sleep: "moon.zzz"
        case .bottle: "waterbottle"
        case .breastfeed: "circle.circle"
        // A custom symbol (`Assets.xcassets/diaper.symbolset`): SF Symbols has no diaper.
        case .diaper: "diaper"
        case .vitaminD: "sun.max"
        }
    }

    /// The kind's glyph; the diaper comes from the asset catalog.
    var image: Image {
        self == .diaper ? Image(symbol) : Image(systemName: symbol)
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

// MARK: Status cards

/// What tapping each status card does; Today decides (start in place, or open a sheet).
struct StatusCardActions {
    let sleep: () -> Void
    let feed: () -> Void
    let diaper: () -> Void
    let vitaminD: () -> Void
}

/// The 2×2 status grid; an odd count makes the last card full width, and nothing tracked drops it.
struct TileGrid: View {
    let kinds: [TrackedKind]
    let model: TodayViewModel
    let format: TodayFormat
    let now: Date
    let vitaminDLate: Bool
    let pendingTile: TodayStore.TileAction?
    /// Offline (PWA `TodayStatusPanel`): no starting a sleep, no one-tap dose.
    let sleepDisabled: Bool
    let vitaminDDisabled: Bool
    let actions: StatusCardActions

    var body: some View {
        if !kinds.isEmpty {
            VStack(spacing: 8) {
                ForEach(Array(stride(from: 0, to: kinds.count, by: 2)), id: \.self) { start in
                    HStack(spacing: 8) {
                        ForEach(kinds[start..<min(start + 2, kinds.count)], id: \.self) { tile($0) }
                    }
                    // Both cards of a row take the taller one's height.
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    @ViewBuilder
    private func tile(_ kind: TrackedKind) -> some View {
        switch kind {
        case .sleep:
            let running = model.runningSleepStartedAt != nil
            StatusCard(
                kindName: "Sleep",
                status: format.sleepTile(runningSince: model.runningSleepStartedAt, awakeSince: model.awakeSince, now: now),
                icon: running ? Image(systemName: "moon.fill") : EventKind.sleep.image,
                tint: EventKind.sleep.tint,
                filled: running,
                pending: pendingTile == .sleep,
                disabled: sleepDisabled,
                action: actions.sleep
            )
            .accessibilityIdentifier("tile-sleep")
        case .feed:
            let kind: EventKind = model.activeBreastfeed != nil || model.lastFeed?.detail.kind == .breastfeed ? .breastfeed : .bottle
            StatusCard(
                kindName: "Feed",
                status: format.feedTile(active: model.activeBreastfeed, lastFeed: model.lastFeed, now: now),
                icon: kind.image,
                tint: kind.tint,
                filled: model.activeBreastfeed != nil,
                action: actions.feed
            )
            .accessibilityIdentifier("tile-feed")
        case .diaper:
            StatusCard(
                kindName: "Diaper",
                status: format.diaperTile(model.lastDiaper, now: now),
                icon: EventKind.diaper.image,
                tint: EventKind.diaper.tint,
                action: actions.diaper
            )
            .accessibilityIdentifier("tile-diaper")
        case .vitaminD:
            let warning = model.vitaminD == nil && vitaminDLate
            StatusCard(
                kindName: "Vitamin D",
                status: format.vitaminDTile(model.vitaminD, pending: pendingTile == .vitaminD),
                icon: EventKind.vitaminD.image,
                tint: warning ? Theme.Colors.warning : EventKind.vitaminD.tint,
                warning: warning,
                pending: pendingTile == .vitaminD,
                disabled: vitaminDDisabled,
                // Taken has nothing to do: the card is inert, as in the PWA.
                action: model.vitaminD == nil ? actions.vitaminD : nil
            )
            .accessibilityIdentifier("tile-vitaminD")
        }
    }
}

/// Two lines, value and when; the colored icon names the kind. A running session fills the card
/// with its kind's color.
private struct StatusCard: View {
    let kindName: LocalizedStringKey
    let status: TileStatus
    let icon: Image
    let tint: Color
    var filled = false
    var warning = false
    /// While its action runs: a spinner in the icon's place, and taps are ignored.
    var pending = false
    var disabled = false
    var action: (() -> Void)?

    var body: some View {
        if let action {
            Button(action: action) { content }.buttonStyle(.plain).disabled(pending || disabled).opacity(disabled ? 0.5 : 1)
        } else {
            content
        }
    }

    private var content: some View {
        HStack(spacing: 10) {
            Group {
                if pending {
                    ProgressView().controlSize(.small).tint(filled ? Theme.Colors.bg : tint)
                } else {
                    icon
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(filled ? Theme.Colors.bg : tint)
                }
            }
            .frame(width: 30, height: 30)
            .background(filled ? Theme.Colors.bg.opacity(0.15) : tint.opacity(0.16), in: .circle)
            .accessibilityLabel(Text(kindName))
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    if warning {
                        Image(systemName: "exclamationmark.triangle.fill").font(.caption2)
                    }
                    Text(verbatim: status.value).font(Theme.Fonts.tileValue)
                }
                .foregroundStyle(filled ? Theme.Colors.bg : warning ? Theme.Colors.warning : Theme.Colors.textPrimary)
                if let meta = status.meta {
                    Text(verbatim: meta)
                        .font(.caption)
                        .foregroundStyle(filled ? Theme.Colors.bg.opacity(0.7) : Theme.Colors.textSecondary)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(9)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(filled ? tint : warning ? Theme.Colors.warningBg : Theme.Colors.surfaceAlt, in: .rect(cornerRadius: 16))
        .overlay {
            if warning { RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.Colors.warningBorder, lineWidth: 1) }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityHint(warning ? Text("Still not given this afternoon.") : Text(verbatim: ""))
    }
}

// MARK: Summary

/// The day in one row: up to three columns, each value in its kind's color over what it counts.
struct SummaryCard: View {
    let rows: [SummaryRowKind]
    let totals: DailyTotals
    let diaperCounts: DiaperCounts
    let format: TodayFormat

    var body: some View {
        HStack(spacing: 0) {
            ForEach(rows, id: \.self) { column($0) }
        }
        .padding(.vertical, 9)
        .background(Theme.Colors.surfaceAlt, in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("summaryCard")
    }

    private func column(_ kind: SummaryRowKind) -> some View {
        // The whole day's feeds, whatever the method, in the breastfeed color.
        let (tint, value, label): (Color, String, String) = switch kind {
        case .sleep: (EventKind.sleep.tint, format.sleepTotal(minutes: totals.sleepMinutes), format.naps(totals.sleepCount))
        case .feed: (EventKind.breastfeed.tint, format.feedTotal(totals), format.feeds(totals.feedCount))
        case .diapers: (EventKind.diaper.tint, String(diaperCounts.total), format.diaperBreakdown(diaperCounts))
        }
        return VStack(spacing: 0) {
            Text(verbatim: value)
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(tint)
                .minimumScaleFactor(0.8)
            Text(verbatim: label)
                .font(.caption2)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
        .lineLimit(1)
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("summaryTotal-\(kind)")
    }
}

// MARK: Timeline

/// The day's rows, newest first, on C′'s rail: time, the kind's colored dot, what happened (and
/// until when), who logged it. Close sleeps are grouped (tap to expand); sessions crossing
/// midnight say so on their second line.
struct TimelineList: View {
    let events: [TimelineEvent]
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
                .fill(Color.white.opacity(0.12))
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
            description: format.eventDescription(event.detail, dayMinutes: TodayRules.partialDayMinutes(event, date: date)),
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
            Button { openEvent(event.id) } label: { content }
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

    private func line(time: String, kind: EventKind, description: String, subline: String?, live: Bool, initial: String?) -> some View {
        HStack(spacing: Self.spacing) {
            Text(verbatim: time)
                .font(.footnote.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(Theme.Colors.textSecondary)
                .frame(width: timeWidth, alignment: .trailing)
            kind.image
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.Colors.bg)
                .frame(width: Self.dotSize, height: Self.dotSize)
                .background(kind.tint, in: .circle)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Text(verbatim: description)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.Colors.textPrimary)
                    if live {
                        Text("LIVE")
                            .font(.caption2.weight(.heavy))
                            .foregroundStyle(Theme.Colors.bg)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(kind.tint, in: .capsule)
                    }
                }
                if let subline {
                    Text(verbatim: subline)
                        .font(.caption2)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            Group {
                if let initial {
                    Text(verbatim: initial)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .background(Circle().fill(Theme.Colors.surfaceAlt).frame(width: 20, height: 20))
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
/// the others (and a running sleep) open their sheet. A running kind shows a dot.
struct QuickActionBar: View {
    let kinds: [QuickActionKind]
    let running: RunningSessions
    let vitaminDGiven: Bool
    let pending: TodayStore.TileAction?
    let sleepDisabled: Bool
    let vitaminDDisabled: Bool
    let action: (QuickActionKind) -> Void

    var body: some View {
        GlassEffectContainer {
            HStack(spacing: 0) {
                ForEach(kinds, id: \.self) { button($0) }
            }
            .padding(.horizontal, 8)
            .glassEffect(.regular.interactive(), in: .capsule)
        }
        .padding(.horizontal, kinds.count > 3 ? 36 : 72)
        .padding(.bottom, 4)
    }

    private func button(_ kind: QuickActionKind) -> some View {
        let (eventKind, name, id, live, busy): (EventKind, LocalizedStringKey, String, Bool, Bool) = switch kind {
        case .sleep: (.sleep, "Sleep", "sleep", running.sleep, pending == .sleep)
        case .breastfeed: (.breastfeed, "Breastfeed", "breastfeed", running.feed, false)
        case .bottle: (.bottle, "Bottle", "bottle", false, false)
        case .diaper: (.diaper, "Diaper", "diaper", false, false)
        case .vitaminD: (.vitaminD, "Vitamin D", "vitaminD", false, pending == .vitaminD)
        }
        let done = kind == .vitaminD && vitaminDGiven
        let disabled = (kind == .sleep && sleepDisabled) || (kind == .vitaminD && vitaminDDisabled)
        return Button { action(kind) } label: {
            Group {
                if busy {
                    ProgressView().tint(eventKind.tint)
                } else {
                    eventKind.image
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(eventKind.tint.opacity(done || disabled ? 0.4 : 1))
                }
            }
            .frame(maxWidth: .infinity, minHeight: 48)
            .overlay(alignment: .topTrailing) {
                if live || done {
                    Image(systemName: done ? "checkmark.circle.fill" : "circle.fill")
                        .font(.system(size: done ? 10 : 7))
                        .foregroundStyle(eventKind.tint)
                        .padding(.top, done ? 8 : 10)
                        .padding(.trailing, 10)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(busy || done || disabled)
        .accessibilityLabel(Text(name))
        .accessibilityValue(live ? Text("Running") : done ? Text("Given today") : Text(verbatim: ""))
        .accessibilityIdentifier("quickAction-\(id)")
    }
}
