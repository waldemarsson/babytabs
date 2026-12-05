import SwiftUI

// Today's building blocks, after the PWA's TodayStatusPanel, StatusTile, TodaySummaryCard and
// Timeline components. Icons are the closest SF Symbols to the PWA's.

extension EventKind {
    var symbol: String {
        switch self {
        case .sleep: "moon.zzz"
        case .bottle: "waterbottle"
        case .breastfeed: "circle.circle"
        case .diaper: "humidity"
        case .vitaminD: "sun.max"
        }
    }

    var tint: Color {
        switch self {
        case .sleep: Theme.Colors.sage
        case .bottle, .breastfeed: Theme.Colors.peach
        case .diaper: Theme.Colors.textSecondary
        case .vitaminD: Theme.Colors.lavender
        }
    }

    var badge: Color {
        switch self {
        case .sleep: Theme.Colors.sageTintBg
        case .bottle, .breastfeed: Theme.Colors.peachTintBg
        case .diaper: Theme.Colors.divider
        case .vitaminD: Theme.Colors.lavenderTintBg
        }
    }
}

// MARK: Tiles

/// The 2×2 status grid; an odd count makes the last tile full width, and nothing tracked drops it.
struct TileGrid: View {
    let kinds: [TrackedKind]
    let model: TodayViewModel
    let format: TodayFormat
    let now: Date
    let vitaminDLate: Bool
    let pendingTile: TodayStore.TileAction?
    let onSleep: () -> Void
    let onVitaminD: () -> Void

    var body: some View {
        if !kinds.isEmpty {
            VStack(spacing: Theme.Spacing.gridGap) {
                ForEach(Array(stride(from: 0, to: kinds.count, by: 2)), id: \.self) { start in
                    HStack(spacing: Theme.Spacing.gridGap) {
                        ForEach(kinds[start..<min(start + 2, kinds.count)], id: \.self) { tile($0) }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func tile(_ kind: TrackedKind) -> some View {
        switch kind {
        case .sleep:
            let running = model.runningSleepStartedAt != nil
            StatusTile(
                label: "Sleep",
                status: format.sleepTile(runningSince: model.runningSleepStartedAt, awakeSince: model.awakeSince, now: now),
                symbol: running ? "moon.fill" : EventKind.sleep.symbol,
                tint: Theme.Colors.sage,
                primary: running,
                pending: pendingTile == .sleep,
                // Starts or stops in place, like the PWA; the hero opens the running sleep.
                action: onSleep
            )
            .accessibilityIdentifier("tile-sleep")
        case .feed:
            let breast = model.activeBreastfeed != nil || model.lastFeed?.detail.kind == .breastfeed
            StatusTile(
                label: "Feed",
                status: format.feedTile(active: model.activeBreastfeed, lastFeed: model.lastFeed, now: now),
                symbol: breast ? EventKind.breastfeed.symbol : EventKind.bottle.symbol,
                tint: breast ? Theme.Colors.sage : Theme.Colors.peach,
                primary: model.activeBreastfeed != nil,
                destination: model.activeBreastfeed != nil ? .breastfeed : .feed
            )
            .accessibilityIdentifier("tile-feed")
        case .diaper:
            StatusTile(
                label: "Diaper",
                status: format.diaperTile(model.lastDiaper, now: now),
                symbol: EventKind.diaper.symbol,
                tint: EventKind.diaper.tint,
                destination: .diaper
            )
            .accessibilityIdentifier("tile-diaper")
        case .vitaminD:
            let warning = model.vitaminD == nil && vitaminDLate
            StatusTile(
                label: "Vitamin D",
                status: format.vitaminDTile(model.vitaminD, pending: pendingTile == .vitaminD),
                symbol: EventKind.vitaminD.symbol,
                tint: warning ? Theme.Colors.warning : Theme.Colors.lavender,
                warning: warning,
                pending: pendingTile == .vitaminD,
                // Taken has nothing to do: the tile is inert, as in the PWA.
                action: model.vitaminD == nil ? onVitaminD : nil
            )
            .accessibilityIdentifier("tile-vitaminD")
        }
    }
}

private struct StatusTile: View {
    let label: LocalizedStringKey
    let status: TileStatus
    let symbol: String
    let tint: Color
    var primary = false
    var warning = false
    /// While its action runs: a spinner in the icon's place, and taps are ignored.
    var pending = false
    var destination: TodayDestination?
    var action: (() -> Void)?

    var body: some View {
        if let destination {
            NavigationLink(value: destination) { content }.buttonStyle(.plain)
        } else if let action {
            Button(action: action) { content }.buttonStyle(.plain).disabled(pending)
        } else {
            content
        }
    }

    private var content: some View {
        HStack(spacing: 8) {
            Group {
                if pending {
                    ProgressView().controlSize(.small).tint(primary ? Theme.Colors.sageTextOn : Theme.Colors.textPrimary)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: 13))
                        .foregroundStyle(primary ? Theme.Colors.sageTextOn : tint)
                }
            }
                .frame(width: 26, height: 26)
                .background(primary ? Theme.Colors.sageTextOn.opacity(0.15) : Theme.Colors.divider, in: .circle)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 3) {
                    if warning {
                        Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 9))
                    }
                    Text(label).font(Theme.Fonts.tileLabel).tracking(0.6).textCase(.uppercase)
                }
                .foregroundStyle(primary ? Theme.Colors.sageTextOn : warning ? Theme.Colors.warning : Theme.Colors.textTertiary)
                Text(verbatim: status.value)
                    .font(Theme.Fonts.tileValue)
                    .foregroundStyle(primary ? Theme.Colors.sageTextOn : warning ? Theme.Colors.warning : Theme.Colors.textPrimary)
                if let meta = status.meta {
                    Text(verbatim: meta)
                        .font(Theme.Fonts.meta)
                        .foregroundStyle(primary ? Theme.Colors.sageTextOn.opacity(0.75) : Theme.Colors.textSecondary)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(primary ? Theme.Colors.sage : warning ? Theme.Colors.warningBg : Theme.Colors.surfaceAlt, in: .rect(cornerRadius: Theme.Radius.tile))
        .overlay {
            if warning { RoundedRectangle(cornerRadius: Theme.Radius.tile).strokeBorder(Theme.Colors.warningBorder, lineWidth: 1) }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityHint(warning ? Text("Still not given this afternoon.") : Text(verbatim: ""))
    }
}

// MARK: Summary card

struct SummaryCard: View {
    let rows: [SummaryRowKind]
    let totals: DailyTotals
    let diaperCounts: DiaperCounts
    let format: TodayFormat

    var body: some View {
        VStack(spacing: 8) {
            ForEach(rows, id: \.self) { row($0) }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Theme.Colors.surfaceAlt, in: .rect(cornerRadius: 20))
        .accessibilityIdentifier("summaryCard")
    }

    private func row(_ kind: SummaryRowKind) -> some View {
        let (symbol, tint, label, breakdown, total): (String, Color, LocalizedStringKey, String, String) = switch kind {
        case .sleep: ("moon.zzz", Theme.Colors.sage, "Sleep", format.naps(totals.sleepCount), format.sleepTotal(minutes: totals.sleepMinutes))
        // The whole day's feeds, whatever the method: the bottle glyph, as in the PWA.
        case .feed: ("waterbottle", Theme.Colors.peach, "Feed", format.feeds(totals.feedCount), format.feedTotal(totals))
        case .diapers: ("humidity", Theme.Colors.textSecondary, "Diapers", format.diaperBreakdown(diaperCounts), String(diaperCounts.total))
        }
        return HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 12)).foregroundStyle(tint).frame(width: 16)
            Text(label).font(Theme.Fonts.caption).foregroundStyle(Theme.Colors.textSecondary)
            Text(verbatim: breakdown)
                .font(Theme.Fonts.meta)
                .foregroundStyle(Theme.Colors.textTertiary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: total)
                .font(Theme.Fonts.tileValue)
                .monospacedDigit()
                .foregroundStyle(Theme.Colors.textPrimary)
                .accessibilityIdentifier("summaryTotal-\(kind)")
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: Timeline

/// The day's rows, newest first, with close sleeps grouped (tap to expand) and day markers on
/// sessions that cross midnight. One shared time column, sized by its widest entry.
struct TimelineList: View {
    let events: [TimelineEvent]
    /// The Stockholm date the list was fetched for.
    let date: String
    let isToday: Bool
    let format: TodayFormat
    /// A running sleep's or breastfeed's row opens its running screen.
    let openRunningSleep: () -> Void
    let openRunningBreastfeed: () -> Void
    /// A completed row opens its edit sheet (vitamin D has none), and long-press offers Delete.
    let openEvent: (String) -> Void
    let deleteEvent: (String) -> Void

    @State private var expanded: Set<String> = []

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 0) {
            ForEach(Array(TodayRules.groupTimelineEvents(events).enumerated()), id: \.offset) { index, item in
                if index > 0 { divider }
                switch item {
                case .event(let event):
                    row(event, nested: false)
                case .sleepGroup(let group):
                    groupRow(group)
                    if expanded.contains(group.id) {
                        ForEach(group.events) { member in
                            divider
                            row(member, nested: true)
                        }
                    }
                }
            }
        }
        // A container, so the row buttons keep their own identifiers.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("timeline")
    }

    private var divider: some View {
        Rectangle().fill(Theme.Colors.divider).frame(height: 1).gridCellUnsizedAxes(.horizontal)
    }

    private func row(_ event: TimelineEvent, nested: Bool) -> some View {
        let running = (event.detail.kind == .sleep || event.detail.kind == .breastfeed) && event.endedAt == nil
        let sleep = event.detail.kind == .sleep
        return GridRow(alignment: .center) {
            timeColumn(format.eventTime(event), at: event.at, endedAt: event.endedAt)
            icon(event.detail.kind)
            let description = Text(verbatim: format.eventDescription(event.detail, dayMinutes: TodayRules.partialDayMinutes(event, date: date)))
                .font(Theme.Fonts.row)
                .foregroundStyle(Theme.Colors.textPrimary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            if running {
                Button(action: sleep ? openRunningSleep : openRunningBreastfeed) { description.contentShape(.rect) }
                    .buttonStyle(.plain)
            } else if event.detail.kind == .vitaminD {
                description.contentShape(.rect).contextMenu { deleteButton(event) }
            } else {
                Button { openEvent(event.id) } label: { description.contentShape(.rect) }
                    .buttonStyle(.plain)
                    .contextMenu { deleteButton(event) }
            }
            Text(verbatim: event.loggedByInitial)
                .font(.custom(Theme.fontFamily, size: 10.5, relativeTo: .caption2).weight(.semibold))
                .foregroundStyle(Theme.Colors.textSecondary)
                .frame(width: 22, height: 22)
                .background(Theme.Colors.surfaceAlt, in: .circle)
        }
        .padding(.vertical, 10)
        .opacity(nested ? 0.8 : 1)
        .accessibilityElement(children: .combine)
        // A GridRow hands its modifiers to each cell, the running row's button included.
        .accessibilityIdentifier(running ? (sleep ? "runningSleepRow" : "runningBreastfeedRow") : "timelineRow")
    }

    private func deleteButton(_ event: TimelineEvent) -> some View {
        Button("Delete", systemImage: "trash", role: .destructive) { deleteEvent(event.id) }
            .accessibilityIdentifier("deleteRowButton")
    }

    private func groupRow(_ group: SleepGroup) -> some View {
        GridRow(alignment: .center) {
            timeColumn(format.sleepGroupTime(at: group.at, endedAt: group.endedAt), at: group.at, endedAt: group.endedAt)
            icon(.sleep)
            Button {
                if expanded.remove(group.id) == nil { expanded.insert(group.id) }
            } label: {
                Text(verbatim: format.sleepGroupDescription(totalMinutes: group.totalMinutes, count: group.events.count))
                    .font(Theme.Fonts.row)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(Text(expanded.contains(group.id) ? "Expanded" : "Collapsed"))
            .accessibilityIdentifier("sleepGroup")
            Color.clear.frame(width: 22, height: 22)
        }
        .padding(.vertical, 10)
    }

    private func timeColumn(_ time: String, at: Date, endedAt: Date?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: time).font(Theme.Fonts.rowTime).monospacedDigit()
            if TodayRules.startedBefore(at, date: date) {
                Text("prev. day").font(Theme.Fonts.meta)
            } else if TodayRules.endedAfter(at: at, endedAt: endedAt, date: date) {
                // "into today" only when the next day really is today.
                Text(isNextDayToday ? "into today" : "into next day").font(Theme.Fonts.meta)
            }
        }
        .foregroundStyle(Theme.Colors.textTertiary)
        .fixedSize()
    }

    private var isNextDayToday: Bool {
        (try? AppTimeZone.nextDateString(date)) == AppTimeZone.appDateString(at: Date())
    }

    private func icon(_ kind: EventKind) -> some View {
        Image(systemName: kind.symbol)
            .font(.system(size: 12))
            .foregroundStyle(kind.tint)
            .frame(width: 26, height: 26)
            .background(kind.badge, in: .circle)
    }
}

// MARK: Placeholders

/// A destination later milestones build; Today links here meanwhile.
struct PlaceholderView: View {
    let title: LocalizedStringKey

    var body: some View {
        VStack(spacing: 16) {
            ScreenHeader(title: title, subtitle: Text("Coming in a later version."))
            Spacer()
        }
        .screenLayout()
        .accessibilityIdentifier("placeholderScreen")
    }
}

/// Settings until I8: who is signed in, and Log out.
struct SettingsPlaceholderView: View {
    let session: AppSession
    @State private var signingOut = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ScreenHeader(title: "Settings", subtitle: Text("Coming in a later version."))
            if let name = session.me?.name {
                Text("Signed in as \(name)")
                    .font(Theme.Fonts.secondary)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .accessibilityIdentifier("homeUserName")
            }
            Spacer()
            Button {
                signingOut = true
                Task { await session.signOut() }
            } label: { PendingLabel(title: "Log out", pending: signingOut) }
                .buttonStyle(DangerButtonStyle())
                .disabled(signingOut)
                .accessibilityIdentifier("logOutButton")
        }
        .screenLayout()
    }
}
