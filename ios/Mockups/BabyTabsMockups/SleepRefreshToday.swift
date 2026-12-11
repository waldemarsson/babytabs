import SwiftUI

// Sleep Refresh captures 1–4: Today awake, the Sleep long-press menu, a running nap and Ultra-Dim
// Night Mode at 03:00 (SWF-68, SWF-72).

/// Day or Ultra-Dim colors (spec D4): pure black, warm amber text, flat fills instead of glass.
struct Palette {
    var night = false
    var bg: Color { night ? .black : SR.bg }
    var card: Color { night ? SR.nightFill : SR.surfaceAlt }
    var primary: Color { night ? SR.amber : SR.textPrimary }
    var secondary: Color { night ? SR.amberDim : SR.textSecondary }
    var tertiary: Color { night ? SR.amberFaint : SR.textTertiary }
    var divider: Color { night ? SR.amber.opacity(0.1) : SR.divider }
    func tint(_ kind: Sample.Kind) -> Color { night ? SR.amberDim : kind.srTint }
}

extension Sample.Kind {
    var srTint: Color {
        switch self {
        case .sleep: SR.sleep
        case .breastfeed: SR.breastfeed
        case .bottle: SR.bottle
        case .diaper: SR.diaper
        case .vitaminD: SR.vitaminD
        }
    }
}

/// A kind's glyph: the drawn diaper (the app's custom symbol isn't in this project), else SF Symbols.
struct SRKindIcon: View {
    let kind: Sample.Kind
    var size: CGFloat = 12
    var filled = true

    var body: some View {
        if kind == .diaper {
            DiaperIcon(size: size)
        } else {
            Image(systemName: filled ? kind.symbol : kind.symbol.replacingOccurrences(of: ".fill", with: ""))
                .font(.system(size: size, weight: .semibold))
        }
    }
}

enum TodayState { case awake, menu, asleep, night }

struct SRToday: View {
    var state = TodayState.awake

    private var pal: Palette { Palette(night: state == .night) }
    private var running: Bool { state == .asleep || state == .night }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                header
                if state != .night { developmentLine }
                predictionLine
                statusList
                daySwitcher
                timeline
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .scrollIndicators(.hidden)
        .background(pal.bg)
        // Under the bar, so the pressed Sleep button stays lit above the dimmed screen.
        .overlay { if state == .menu { sleepMenu } }
        .safeAreaInset(edge: .bottom) { quickActions }
    }

    // MARK: Header

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: state == .night ? tr("Good night", "God natt") : tr("Good afternoon", "God eftermiddag"))
                    .font(.footnote).foregroundStyle(pal.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(verbatim: Sample.babyName).font(.title2.weight(.bold)).foregroundStyle(pal.primary)
                    Text(verbatim: tr("9 weeks", "9 veckor")).font(.footnote).foregroundStyle(pal.secondary)
                }
            }
            Spacer()
            if state == .night {
                // Flat, dim circles: no glass at night.
                HStack(spacing: 8) {
                    nightIcon("moon.haze.fill")
                    nightIcon("chart.bar.xaxis")
                    nightIcon("person.crop.circle")
                }
            } else {
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        glassIcon("chart.bar.xaxis")
                        glassIcon("person.crop.circle")
                    }
                }
            }
        }
    }

    private func glassIcon(_ symbol: String) -> some View {
        Button {
        } label: {
            Image(systemName: symbol).font(.body.weight(.semibold)).frame(width: 24, height: 24)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .tint(SR.textPrimary)
    }

    private func nightIcon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.body.weight(.semibold))
            .foregroundStyle(SR.amberDim)
            .frame(width: 44, height: 44)
            .background(SR.nightFill, in: .circle)
    }

    private var developmentLine: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles").font(.footnote).foregroundStyle(SR.sage)
            Text(verbatim: tr("Week 9 · Discovering hands", "Vecka 9 · Upptäcker händerna"))
                .font(.subheadline.weight(.semibold)).foregroundStyle(SR.textPrimary).layoutPriority(1)
            Spacer(minLength: 0)
            chevron
        }
        .lineLimit(1)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(SR.surfaceAlt, in: .rect(cornerRadius: 14))
    }

    private var chevron: some View {
        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(pal.tertiary)
    }

    // MARK: Prediction line

    /// One line, as shipped (`TodayView.swift` `SleepPredictionLine`), plus a slim wake-window
    /// accent along its bottom edge: how much of the typical awake time has passed.
    private var predictionLine: some View {
        let headline: String
        let progress: Double
        switch state {
        case .awake, .menu:
            headline = tr(
                "Next nap \(hm(SRDay.nextNapWindow.start))–\(hm(SRDay.nextNapWindow.end)) · In 15 min",
                "Nästa tupplur \(hm(SRDay.nextNapWindow.start))–\(hm(SRDay.nextNapWindow.end)) · Om 15 min")
            progress = Double(SRDay.now - SRDay.awakeSince) / Double(SRDay.wakeWindow)
        case .asleep:
            headline = "Expected wake \(hm(SRDay.expectedWake.start))–\(hm(SRDay.expectedWake.end))"
            progress = Double(SRDay.now - SRDay.runningNapStart) / 50
        case .night:
            headline = "Morning wake 06:00–06:30"
            progress = Double(SRDay.nightNow + 1440 - SRDay.nightStart) / Double(8 * 60 + 15)
        }
        let tint = pal.night ? SR.amber : SR.sleep
        return HStack(spacing: 8) {
            Image(systemName: state == .night || state == .asleep ? "sun.horizon.fill" : "moon.zzz.fill")
                .font(.footnote)
            Text(verbatim: headline)
                .font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            chevron
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .background(pal.night ? .clear : SR.sleep.opacity(0.14), in: .rect(cornerRadius: 14))
        .background(pal.card, in: .rect(cornerRadius: 14))
        .overlay(alignment: .bottomLeading) {
            GeometryReader { proxy in
                Capsule().fill(tint.opacity(0.2)).frame(height: 3)
                    .overlay(alignment: .leading) {
                        Capsule().fill(tint.opacity(pal.night ? 0.6 : 0.9))
                            .frame(width: proxy.size.width * min(1, progress), height: 3)
                    }
            }
            .frame(height: 3)
            .padding(.horizontal, 12)
            .padding(.bottom, 5)
        }
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(tint.opacity(pal.night ? 0.2 : 0.35), lineWidth: 1))
    }

    // MARK: Status list

    private struct Row {
        let kind: Sample.Kind
        let status: String
        let meta: String
        var total: String?
        var totalMeta: String?
        var running = false
    }

    private var rows: [Row] {
        let sleepTotal: Row
        let night = dur(SRDay.nightMinutes)
        let naps = tr(
            "\(SRDay.napCount) naps \(dur(SRDay.napMinutes))", "\(SRDay.napCount) tupplurar \(dur(SRDay.napMinutes))")
        switch state {
        case .awake, .menu:
            sleepTotal = Row(
                kind: .sleep, status: tr("Awake", "Vaken"), meta: tr("1h 50m ago", "1 h 50 min sedan"),
                total: dur(SRDay.nightMinutes + SRDay.napMinutes),
                totalMeta: tr("\(night) night · \(naps)", "\(night) natt · \(naps)"))
        case .asleep:
            sleepTotal = Row(
                kind: .sleep, status: "Asleep", meta: "18 min",
                total: dur(SRDay.nightMinutes + SRDay.napMinutes + 18),
                totalMeta: "\(night) night · 3 naps \(dur(SRDay.napMinutes + 18))", running: true)
        case .night:
            return [
                Row(kind: .sleep, status: "Asleep", meta: "5h 00m", total: "3h 00m", totalMeta: "night", running: true),
                Row(kind: .bottle, status: "Bottle · 150 ml", meta: "5h 30m ago"),
                Row(kind: .diaper, status: "Wet", meta: "5h 40m ago"),
                Row(kind: .vitaminD, status: "Due today", meta: "reminder 09:00"),
            ]
        }
        return [
            sleepTotal,
            Row(
                kind: .bottle, status: tr("Bottle · 120 ml", "Flaska · 120 ml"), meta: tr("1h ago", "1 h sedan"),
                total: tr("18m · 210 ml", "18 min · 210 ml"), totalMeta: tr("3 feeds", "3 måltider")),
            Row(
                kind: .diaper, status: tr("Small Pee", "Lite kiss"), meta: tr("45m ago", "45 min sedan"), total: "2",
                totalMeta: tr("2 pee · 1 poop", "2 kiss · 1 bajs")),
            Row(
                kind: .vitaminD, status: tr("Given", "Given"),
                meta: tr("09:10 by \(Sample.vitaminDBy)", "09:10 av \(Sample.vitaminDBy)")),
        ]
    }

    private var statusList: some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                if index > 0 { pal.divider.frame(height: 1) }
                statusRow(row)
            }
        }
        .background(pal.card)
        .clipShape(.rect(cornerRadius: 16))
    }

    private func statusRow(_ row: Row) -> some View {
        // A running sleep fills its row (dim amber at night) and opens the running sheet (SWF-68 A3).
        let fill: Color = row.running ? (pal.night ? SR.amber.opacity(0.16) : SR.sleep) : .clear
        let primary: Color = row.running && !pal.night ? SR.bg : pal.primary
        let secondary: Color = row.running && !pal.night ? SR.bg.opacity(0.7) : pal.secondary
        let tint: Color =
            row.running && !pal.night ? SR.bg : row.kind == .bottle ? pal.tint(.breastfeed) : pal.tint(row.kind)
        var line = AttributedString(row.status)
        line.font = .subheadline.weight(.semibold)
        line.foregroundColor = primary
        var meta = AttributedString(" · \(row.meta)")
        meta.font = .footnote
        meta.foregroundColor = secondary
        let status = Text(line + meta)
        let icon = SRKindIcon(kind: row.kind, size: 12, filled: false)
            .foregroundStyle(row.running && !pal.night ? SR.bg : pal.tint(row.kind))
            .frame(width: 24, height: 24)
            .background((row.running && !pal.night ? SR.bg : pal.tint(row.kind)).opacity(0.16), in: .circle)
        // Right-aligned beside the status; left-aligned under it when the line doesn't fit (Swedish).
        let total = { (alignment: HorizontalAlignment) in
            VStack(alignment: alignment, spacing: 0) {
                if let value = row.total {
                    Text(verbatim: value).font(.footnote.weight(.bold)).monospacedDigit().foregroundStyle(tint)
                }
                if let meta = row.totalMeta {
                    Text(verbatim: meta).font(.caption2).foregroundStyle(secondary)
                }
            }
        }
        return HStack(spacing: 10) {
            icon
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    status.lineLimit(1)
                    Spacer(minLength: 8)
                    total(.trailing).lineLimit(1).fixedSize()
                }
                VStack(alignment: .leading, spacing: 1) {
                    status.lineLimit(1)
                    total(.leading).lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if row.running {
                Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(fill)
    }

    // MARK: Day switcher

    /// The day, a calendar-jump affordance next to it (SWF-68), and ‹ ›.
    private var daySwitcher: some View {
        HStack(spacing: 6) {
            Text(verbatim: tr("Today, Dec 6", "I dag, 6 dec")).font(.headline).foregroundStyle(pal.primary)
            Image(systemName: "calendar")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(pal.night ? SR.amberDim : SR.sage)
                .frame(width: 30, height: 26)
                .background(pal.night ? SR.nightFill : SR.sage.opacity(0.14), in: .capsule)
            Spacer()
            Image(systemName: "chevron.left").font(.body.weight(.semibold)).foregroundStyle(pal.secondary)
                .frame(width: 36, height: 30)
            Image(systemName: "chevron.right").font(.body.weight(.semibold))
                .foregroundStyle(pal.night ? SR.amberFaint.opacity(0.5) : SR.textDisabled).frame(width: 36, height: 30)
        }
        .padding(.top, 2)
    }

    // MARK: Timeline

    private struct Event {
        let time: String
        let kind: Sample.Kind
        let text: String
        var subline: String?
        var by: String?
        var live = false
    }

    private var events: [Event] {
        let nightText = tr(
            "\(dur(8 * 60 + 10)) (\(dur(SRDay.nightMinutes)) today)",
            "\(dur(8 * 60 + 10)) (\(dur(SRDay.nightMinutes)) i dag)")
        let base = [
            Event(time: "13:45", kind: .diaper, text: tr("Small Pee", "Lite kiss"), by: "B"),
            Event(time: "13:30", kind: .bottle, text: "120 ml", by: "B"),
            Event(time: "12:50", kind: .breastfeed, text: tr("18m · L10/R8", "18 min · V10/H8"), by: "A"),
            Event(time: "12:10", kind: .sleep, text: "30 min", subline: tr("until 12:40", "till 12:40"), by: "B"),
            Event(time: "09:10", kind: .vitaminD, text: tr("5 drops", "5 droppar"), by: "A"),
            Event(time: "08:15", kind: .sleep, text: "30 min", subline: tr("until 08:45", "till 08:45"), by: "A"),
            Event(time: "07:20", kind: .diaper, text: tr("Large Both", "Mycket båda"), by: "A"),
            Event(time: "07:05", kind: .bottle, text: "90 ml", by: "A"),
            Event(
                time: "22:00", kind: .sleep, text: nightText,
                subline: tr("prev. day · until 06:10", "föreg. dag · till 06:10"), by: "A"),
        ]
        switch state {
        case .awake, .menu: return base
        case .asleep: return [Event(time: "14:12", kind: .sleep, text: "18 min", by: "B", live: true)] + base
        case .night:
            return [
                Event(
                    time: "22:00", kind: .sleep, text: "5h 00m (3h 00m today)", subline: "prev. day", by: "A",
                    live: true)
            ]
        }
    }

    private var timeline: some View {
        VStack(spacing: 0) {
            ForEach(Array(events.enumerated()), id: \.offset) { _, event in
                HStack(spacing: 10) {
                    Text(verbatim: event.time).font(.footnote.weight(.medium)).monospacedDigit()
                        .foregroundStyle(pal.secondary).frame(width: 40, alignment: .trailing)
                    SRKindIcon(kind: event.kind, size: 11)
                        .foregroundStyle(pal.bg)
                        .frame(width: 24, height: 24)
                        .background(pal.tint(event.kind), in: .circle)
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 6) {
                            Text(verbatim: event.text).font(.subheadline.weight(.semibold)).foregroundStyle(pal.primary)
                            if event.live {
                                Text(verbatim: "LIVE").font(.caption2.weight(.heavy)).foregroundStyle(pal.bg)
                                    .padding(.horizontal, 5).padding(.vertical, 1)
                                    .background(pal.tint(event.kind), in: .capsule)
                            }
                        }
                        if let subline = event.subline {
                            Text(verbatim: subline).font(.caption2).foregroundStyle(pal.secondary)
                        }
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                    if let by = event.by {
                        Text(verbatim: by).font(.caption2.weight(.bold)).foregroundStyle(pal.secondary)
                            .background(Circle().fill(pal.card).frame(width: 20, height: 20)).frame(width: 20)
                    }
                }
                .frame(minHeight: 38)
            }
        }
        .background(alignment: .leading) {
            Rectangle().fill((pal.night ? SR.amber : .white).opacity(0.12)).frame(width: 2)
                .padding(.vertical, 19).padding(.leading, 40 + 10 + 11)
        }
    }

    // MARK: Quick actions

    private var quickActions: some View {
        let kinds: [Sample.Kind] = [.sleep, .breastfeed, .bottle, .diaper, .vitaminD]
        let bar = HStack(spacing: 0) {
            ForEach(kinds, id: \.self) { kind in
                let live = kind == .sleep && running
                let done = kind == .vitaminD && state != .night
                SRKindIcon(kind: kind, size: 18, filled: false)
                    .foregroundStyle(live ? pal.bg : pal.tint(kind).opacity(done ? 0.4 : 1))
                    .frame(width: 36, height: 36)
                    .background(live ? (pal.night ? SR.amberDim : SR.sleep) : .clear, in: .circle)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .overlay(alignment: .topTrailing) {
                        if done {
                            Image(systemName: "checkmark.circle.fill").font(.system(size: 10))
                                .foregroundStyle(pal.tint(kind)).padding(.top, 8).padding(.trailing, 10)
                        }
                    }
                    .scaleEffect(kind == .sleep && state == .menu ? 1.15 : 1)
            }
        }
        .padding(.horizontal, 8)
        return Group {
            if pal.night {
                bar.background(SR.nightFill, in: .capsule)
                    .overlay(Capsule().strokeBorder(SR.amber.opacity(0.12)))
            } else {
                GlassEffectContainer { bar.glassEffect(.regular.interactive(), in: .capsule) }
            }
        }
        .padding(.horizontal, 36)
        .padding(.bottom, 4)
    }

    // MARK: Long-press menu

    /// The Sleep button's long-press menu, drawn static: `simctl launch` can't open a context menu.
    private var sleepMenu: some View {
        ZStack(alignment: .bottomLeading) {
            Color.black.opacity(0.35).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 0) {
                menuItem("Start sleep now", symbol: "moon.zzz")
                Divider().overlay(SR.divider)
                menuItem("Started 10m ago", symbol: "gobackward.10")
                Divider().overlay(SR.divider)
                menuItem("Log past sleep", symbol: "clock.arrow.circlepath")
            }
            .frame(width: 250)
            .glassEffect(.regular, in: .rect(cornerRadius: 22))
            .padding(.leading, 40)
            .padding(.bottom, 8)
        }
    }

    private func menuItem(_ title: String, symbol: String) -> some View {
        HStack {
            Text(verbatim: title).font(.body).foregroundStyle(SR.textPrimary)
            Spacer()
            Image(systemName: symbol).font(.body).foregroundStyle(SR.textPrimary)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 13)
    }
}
