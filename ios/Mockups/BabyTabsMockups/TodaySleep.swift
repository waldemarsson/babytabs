import SwiftUI

// Today sleep (SWF-77): the prediction line and the Sleep row on Today, redrawn four ways next to
// the shipping layout, from small polish (A) to a merged Sleep card (C) and a 24-hour strip (D).
// Drawn on the Sleep Refresh tokens (`SR`); `-direction T -screen <variant>-<state> [-lang sv]`.

enum TSVariant: String, CaseIterable {
    /// The shipping layout, for comparison.
    case current
    /// A · Small: the accent becomes the card's bottom edge; the Sleep row gets a fixed two-line shape.
    case polish
    /// B · Medium: the prediction card fills as it progresses; the Sleep row shows night vs naps as a bar.
    case split
    /// C · Bigger: prediction and Sleep row merge into one Sleep card with a timed track and three stats.
    case card
    /// C1: C with the window's start time marked above the track, where the shaded window begins.
    case cardstart
    /// C2: C with the time left until the window in the label under the track, asleep too.
    case cardleft
    /// C2 with one section of the track pressed: what has passed, the wait, or the window.
    case tapdone, tapwait, tapwindow
    /// D · Bigger: one Sleep card with today's 24-hour strip (logged, running, predicted) and three stats.
    case strip
}

enum TSState: String, CaseIterable { case asleep, awake }

/// One synthetic Saturday (no real data): night until 07:05, then naps. Asleep at 21:47 in a
/// bedtime sleep from 21:02 (five naps done); awake at 16:05 since 14:50 (three naps done).
enum TSDay {
    static let nightEnd = 7 * 60 + 5
    static let naps: [(start: Int, end: Int)] = [
        (8 * 60 + 5, 9 * 60 + 15), (11 * 60 + 10, 12 * 60 + 35), (14 * 60 + 20, 14 * 60 + 50),
        (17 * 60 + 15, 17 * 60 + 45), (19 * 60 + 5, 19 * 60 + 35),
    ]

    static func now(_ state: TSState) -> Int { state == .asleep ? 21 * 60 + 47 : 16 * 60 + 5 }
    static func doneNaps(_ state: TSState) -> [(start: Int, end: Int)] {
        Array(naps.prefix(state == .asleep ? 5 : 3))
    }
    static func napMinutes(_ state: TSState) -> Int { doneNaps(state).reduce(0) { $0 + $1.end - $1.start } }
    static func total(_ state: TSState) -> Int { nightEnd + napMinutes(state) }

    /// Where the current stretch started and the window it aims at (the next day's wake, or the next
    /// nap), in minutes on today's clock; the asleep window runs past midnight.
    static func stretch(_ state: TSState) -> (start: Int, windowStart: Int, windowEnd: Int, point: Int) {
        state == .asleep
            ? (21 * 60 + 2, 1440 + 7 * 60 + 10, 1440 + 8 * 60 + 10, 1440 + 7 * 60 + 40)
            : (14 * 60 + 50, 16 * 60 + 55, 17 * 60 + 25, 17 * 60 + 10)
    }

    static func elapsed(_ state: TSState) -> Int { now(state) - stretch(state).start }
    static func progress(_ state: TSState) -> Double {
        let s = stretch(state)
        return Double(elapsed(state)) / Double(s.point - s.start)
    }
}

struct TodaySleep: View {
    let variant: TSVariant
    let state: TSState

    static let screens = TSVariant.allCases.flatMap { v in TSState.allCases.map { "\(v.rawValue)-\($0.rawValue)" } }

    init?(screen: String) {
        let parts = screen.split(separator: "-").map(String.init)
        guard parts.count == 2, let variant = TSVariant(rawValue: parts[0]), let state = TSState(rawValue: parts[1])
        else { return nil }
        self.variant = variant
        self.state = state
    }

    private var asleep: Bool { state == .asleep }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                header
                developmentLine
                switch variant {
                case .current:
                    predictionLine(edge: .inset)
                    statusList(sleep: AnyView(currentSleepRow))
                case .polish:
                    predictionLine(edge: .flush)
                    statusList(sleep: AnyView(polishSleepRow))
                case .split:
                    predictionLine(edge: .fill)
                    statusList(sleep: AnyView(splitSleepRow))
                case .card, .cardstart, .cardleft:
                    sleepCard(startTick: variant == .cardstart, timeLeft: variant == .cardleft)
                case .tapdone:
                    sleepCard(startTick: false, timeLeft: true, pressed: .done)
                case .tapwait:
                    sleepCard(startTick: false, timeLeft: true, pressed: .wait)
                case .tapwindow:
                    sleepCard(startTick: false, timeLeft: true, pressed: .window)
                    statusList(sleep: nil)
                case .strip:
                    stripCard
                    statusList(sleep: nil)
                }
                daySwitcher
                timeline
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .scrollIndicators(.hidden)
        .background(SR.bg)
        .safeAreaInset(edge: .bottom) { quickActions }
    }

    // MARK: Shared copy

    private var nightText: String { dur(TSDay.nightEnd) }
    private var napText: String { dur(TSDay.napMinutes(state)) }
    private var napCount: Int { TSDay.doneNaps(state).count }
    private var napCountText: String { tr("\(napCount) naps", "\(napCount) tupplurar") }
    private var totalText: String { dur(TSDay.total(state)) }
    private var statusText: String { asleep ? tr("Asleep", "Sover") : tr("Awake", "Vaken") }
    private var elapsedText: String {
        asleep
            ? dur(TSDay.elapsed(state)) : tr("\(dur(TSDay.elapsed(state))) ago", "\(dur(TSDay.elapsed(state))) sedan")
    }
    private var windowText: String {
        let s = TSDay.stretch(state)
        return "\(hm(s.windowStart))–\(hm(s.windowEnd))"
    }
    private var headline: String {
        asleep
            ? tr("Morning wake \(windowText)", "Morgonuppvaknande \(windowText)")
            : tr("Next nap \(windowText) · In 50 min", "Nästa tupplur \(windowText) · Om 50 min")
    }

    // MARK: Header

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: asleep ? tr("Good evening", "God kväll") : tr("Good afternoon", "God eftermiddag"))
                    .font(.footnote).foregroundStyle(SR.textSecondary)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(verbatim: Sample.babyName).font(.title2.weight(.bold)).foregroundStyle(SR.textPrimary)
                    Text(verbatim: tr("4 mo 2 w", "4 mån 2 v")).font(.footnote).foregroundStyle(SR.textSecondary)
                }
            }
            Spacer()
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(["chart.bar.xaxis", "person.crop.circle"], id: \.self) { symbol in
                        Button {
                        } label: {
                            Image(systemName: symbol).font(.body.weight(.semibold)).frame(width: 24, height: 24)
                        }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.circle)
                        .tint(SR.textPrimary)
                    }
                }
            }
        }
    }

    private var developmentLine: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles").font(.footnote).foregroundStyle(SR.sage)
            Text(verbatim: tr("Week 20 · Rolling over", "Vecka 20 · Rullar runt"))
                .font(.subheadline.weight(.semibold)).foregroundStyle(SR.textPrimary)
            Spacer(minLength: 0)
            chevron
        }
        .lineLimit(1)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(SR.surfaceAlt, in: .rect(cornerRadius: 14))
    }

    private var chevron: some View {
        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(SR.textTertiary)
    }

    // MARK: Prediction line

    enum ProgressEdge {
        /// Shipping: a slim capsule inset along the bottom, under the text.
        case inset
        /// A: a full-width bar that is the card's own bottom edge.
        case flush
        /// B: the card's tint itself fills from the left.
        case fill
    }

    private func predictionLine(edge: ProgressEdge) -> some View {
        let progress = min(1, TSDay.progress(state))
        let line = HStack(spacing: 8) {
            Image(systemName: "moon.zzz.fill").font(.footnote)
            // B wraps rather than cut the window behind its percentage.
            Text(verbatim: headline).font(.subheadline.weight(.semibold)).lineLimit(edge == .fill ? 2 : 1)
            Spacer(minLength: 0)
            if edge == .fill {
                Text(verbatim: "\(Int((progress * 100).rounded())) %").font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(SR.sleep.opacity(0.8))
            }
            chevron
        }
        .lineLimit(1)
        .foregroundStyle(SR.sleep)
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, edge == .fill ? 10 : 12)
        let shape = RoundedRectangle(cornerRadius: 14)
        return
            line
            .background {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        SR.surfaceAlt
                        SR.sleep.opacity(0.14)
                        if edge == .fill { SR.sleep.opacity(0.3).frame(width: proxy.size.width * progress) }
                    }
                }
            }
            .overlay(alignment: .bottom) {
                GeometryReader { proxy in
                    switch edge {
                    case .inset:
                        Capsule().fill(SR.sleep.opacity(0.2)).frame(height: 3)
                            .overlay(alignment: .leading) {
                                Capsule().fill(SR.sleep.opacity(0.9)).frame(width: (proxy.size.width) * progress)
                            }
                    case .flush:
                        Rectangle().fill(SR.sleep.opacity(0.18))
                            .overlay(alignment: .leading) {
                                Rectangle().fill(SR.sleep).frame(width: proxy.size.width * progress)
                            }
                    case .fill:
                        EmptyView()
                    }
                }
                .frame(height: edge == .flush ? 4 : 3)
                .padding(.horizontal, edge == .inset ? 12 : 0)
                .padding(.bottom, edge == .inset ? 5 : 0)
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(SR.sleep.opacity(0.35), lineWidth: 1))
    }

    // MARK: Status list

    private func statusList(sleep: AnyView?) -> some View {
        VStack(spacing: 0) {
            if let sleep {
                sleep
                SR.divider.frame(height: 1)
            }
            plainRow(
                kind: .breastfeed, status: tr("L9/R0", "V9/H0"), meta: tr("50 min ago", "50 min sedan"),
                total: dur(65), totalMeta: tr("8 feeds", "8 matningar"))
            SR.divider.frame(height: 1)
            plainRow(kind: .vitaminD, status: Sample.vitaminDBy, meta: "09:40")
        }
        .background(SR.surfaceAlt)
        .clipShape(.rect(cornerRadius: 16))
    }

    private func icon(_ kind: Sample.Kind, on fill: Bool, moon: Bool = false) -> some View {
        let tint = fill ? SR.bg : kind.srTint
        return Group {
            if moon {
                Image(systemName: "moon.fill").font(.system(size: 12, weight: .semibold))
            } else {
                SRKindIcon(kind: kind, size: 12, filled: false)
            }
        }
        .foregroundStyle(tint)
        .frame(width: 24, height: 24)
        .background(tint.opacity(fill ? 0.15 : 0.16), in: .circle)
    }

    private func statusLine(_ status: String, _ meta: String?, primary: Color, secondary: Color) -> AttributedString {
        var line = AttributedString(status)
        line.font = .subheadline.weight(.semibold)
        line.foregroundColor = primary
        if let meta {
            var rest = AttributedString(" · \(meta)")
            rest.font = .footnote
            rest.foregroundColor = secondary
            line += rest
        }
        return line
    }

    /// Feed and vitamin D: unchanged in every variant (status left, total over its count right).
    private func plainRow(
        kind: Sample.Kind, status: String, meta: String, total: String? = nil, totalMeta: String? = nil
    )
        -> some View
    {
        HStack(spacing: 10) {
            icon(kind, on: false)
            Text(statusLine(status, meta, primary: SR.textPrimary, secondary: SR.textSecondary)).lineLimit(1)
            Spacer(minLength: 8)
            if let total {
                VStack(alignment: .trailing, spacing: 0) {
                    Text(verbatim: total).font(.footnote.weight(.bold)).monospacedDigit().foregroundStyle(SR.breastfeed)
                    if let totalMeta { Text(verbatim: totalMeta).font(.caption2).foregroundStyle(SR.textSecondary) }
                }
                .fixedSize()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(minHeight: 44)
    }

    /// The running row fills purple with dark text, as shipped; awake it stays on the card.
    private var fill: Color { asleep ? SR.sleep : .clear }
    private var primary: Color { asleep ? SR.bg : SR.textPrimary }
    private var secondary: Color { asleep ? SR.bg.opacity(0.7) : SR.textSecondary }
    private var accent: Color { asleep ? SR.bg : SR.sleep }

    /// Shipping: total and the whole meta inline, wrapping when it doesn't fit (`StatusListRow`).
    private var currentSleepRow: some View {
        let meta = tr(
            "\(nightText) night · \(napCountText) \(napText)", "\(nightText) natt · \(napCountText) \(napText)")
        var total = AttributedString(totalText)
        total.font = .footnote.weight(.bold)
        total.foregroundColor = accent
        var rest = AttributedString(" · \(meta)")
        rest.font = .footnote
        rest.foregroundColor = secondary
        let status = Text(statusLine(statusText, elapsedText, primary: primary, secondary: secondary))
        return HStack(spacing: 6) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    icon(.sleep, on: asleep, moon: asleep)
                    status.lineLimit(1)
                    Spacer(minLength: 8)
                    Text(total + rest).lineLimit(1).fixedSize()
                }
                HStack(alignment: .top, spacing: 10) {
                    icon(.sleep, on: asleep, moon: asleep)
                    VStack(alignment: .leading, spacing: 1) {
                        status.lineLimit(2)
                        Text(total + rest)
                    }
                    Spacer(minLength: 0)
                }
            }
            if asleep { Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(secondary) }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(fill)
    }

    /// A: always two lines. Status left, the day's total right (as Feed), and under the status the
    /// split, each part behind its own glyph so the numbers don't run together.
    private var polishSleepRow: some View {
        HStack(alignment: .center, spacing: 10) {
            icon(.sleep, on: asleep, moon: asleep)
            VStack(alignment: .leading, spacing: 2) {
                Text(statusLine(statusText, elapsedText, primary: primary, secondary: secondary)).lineLimit(1)
                HStack(spacing: 10) {
                    Label(nightText, systemImage: "moon.stars.fill")
                    Label("\(napText) · \(napCount)", systemImage: "sun.max.fill")
                }
                .labelStyle(TSCompactLabel())
                .font(.caption)
                .foregroundStyle(secondary)
                .lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 0) {
                Text(verbatim: totalText).font(.footnote.weight(.bold)).monospacedDigit().foregroundStyle(accent)
                Text(verbatim: tr("today", "idag")).font(.caption2).foregroundStyle(secondary)
            }
            .fixedSize()
            if asleep { Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(secondary) }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(fill)
    }

    /// B: the status line, then the day as a bar (night | naps | rest of 24 h) with its legend.
    private var splitSleepRow: some View {
        let nightColor = asleep ? SR.bg.opacity(0.85) : SR.night
        let napColor = asleep ? SR.bg.opacity(0.45) : SR.sleep
        return HStack(alignment: .top, spacing: 10) {
            icon(.sleep, on: asleep, moon: asleep)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(statusLine(statusText, elapsedText, primary: primary, secondary: secondary)).lineLimit(1)
                    Spacer(minLength: 8)
                    Text(verbatim: totalText).font(.footnote.weight(.bold)).monospacedDigit().foregroundStyle(accent)
                }
                GeometryReader { proxy in
                    let w = proxy.size.width
                    HStack(spacing: 2) {
                        nightColor.frame(width: w * Double(TSDay.nightEnd) / 1440)
                        napColor.frame(width: w * Double(TSDay.napMinutes(state)) / 1440)
                        Spacer(minLength: 0)
                    }
                    .background(asleep ? SR.bg.opacity(0.12) : Color.white.opacity(0.06))
                    .clipShape(.capsule)
                }
                .frame(height: 6)
                HStack(spacing: 12) {
                    legend(nightColor, tr("Night \(nightText)", "Natt \(nightText)"))
                    legend(napColor, "\(napCountText) \(napText)")
                }
                .font(.caption)
                .foregroundStyle(secondary)
                .lineLimit(1)
            }
            if asleep {
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(secondary)
                    .frame(maxHeight: .infinity)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(fill)
    }

    private func legend(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(verbatim: text)
        }
    }

    // MARK: C · Sleep card

    /// C: prediction line and Sleep row in one card. The stretch so far is big; the track runs from
    /// its start to the end of the window, with the window shaded; three stats close it.
    enum TrackPart { case done, wait, window }

    /// What a press on a section of the track shows: its length and its clock range.
    private func callout(_ part: TrackPart) -> (title: String, range: String) {
        let s = TSDay.stretch(state)
        let now = TSDay.now(state)
        switch part {
        case .done:
            return (
                asleep
                    ? tr("Slept \(dur(now - s.start))", "Sovit \(dur(now - s.start))")
                    : tr("Awake \(dur(now - s.start))", "Vaken \(dur(now - s.start))"),
                "\(hm(s.start))–\(hm(now))"
            )
        case .wait:
            return (
                tr("\(dur(s.windowStart - now)) to the window", "\(dur(s.windowStart - now)) till fönstret"),
                "\(hm(now))–\(hm(s.windowStart))"
            )
        case .window:
            let length = dur(s.windowEnd - s.windowStart)
            return (
                asleep
                    ? tr("Wake window · \(length)", "Uppvakningsfönster · \(length)")
                    : tr("Nap window · \(length)", "Tupplursfönster · \(length)"),
                windowText
            )
        }
    }

    private func sleepCard(startTick: Bool, timeLeft: Bool, pressed: TrackPart? = nil) -> some View {
        let s = TSDay.stretch(state)
        let span = Double(s.windowEnd - s.start)
        let wake = tr("Wake \(windowText)", "Vaknar \(windowText)")
        let until = dur(s.windowStart - TSDay.now(state))
        let left = tr(" · In \(until)", " · Om \(until)")
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: asleep ? "moon.fill" : "sun.max.fill").font(.subheadline)
                    .foregroundStyle(SR.sleep)
                Text(verbatim: statusText).font(.subheadline.weight(.semibold)).foregroundStyle(SR.textPrimary)
                Text(verbatim: dur(TSDay.elapsed(state))).font(.title3.weight(.bold)).monospacedDigit()
                    .foregroundStyle(SR.textPrimary)
                Spacer(minLength: 0)
                Text(verbatim: tr("since \(hm(s.start))", "sedan \(hm(s.start))")).font(.footnote)
                    .foregroundStyle(SR.textSecondary)
                chevron
            }
            VStack(spacing: 5) {
                if startTick {
                    GeometryReader { proxy in
                        let x = proxy.size.width * Double(s.windowStart - s.start) / span
                        Text(verbatim: hm(s.windowStart)).font(.caption.weight(.semibold)).monospacedDigit()
                            .foregroundStyle(SR.sleep).fixedSize()
                            .position(x: min(max(x, 20), proxy.size.width - 20), y: 7)
                    }
                    .frame(height: 14)
                }
                GeometryReader { proxy in
                    let w = proxy.size.width
                    let x = { (minute: Int) in w * Double(minute - s.start) / span }
                    let now = x(TSDay.now(state))
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.08))
                        Capsule().fill(SR.sleep.opacity(0.35)).frame(width: w - x(s.windowStart))
                            .offset(x: x(s.windowStart))
                        Capsule().fill(SR.sleep).frame(width: max(8, now))
                        if startTick {
                            Rectangle().fill(SR.textPrimary.opacity(0.7)).frame(width: 2, height: 18)
                                .offset(x: x(s.windowStart) - 1)
                        }
                        Circle().fill(SR.textPrimary).frame(width: 12, height: 12)
                            .overlay(Circle().strokeBorder(SR.sleep, lineWidth: 2))
                            .offset(x: max(0, now - 6))
                        if let pressed {
                            let range =
                                switch pressed {
                                case .done: (0.0, now)
                                case .wait: (now, x(s.windowStart))
                                case .window: (x(s.windowStart), w)
                                }
                            let text = callout(pressed)
                            Capsule().strokeBorder(SR.textPrimary, lineWidth: 2)
                                .frame(width: max(12, range.1 - range.0) + 6, height: 18)
                                .offset(x: range.0 - 3)
                            VStack(spacing: 0) {
                                Text(verbatim: text.title).font(.caption.weight(.bold))
                                Text(verbatim: text.range).font(.caption2).monospacedDigit()
                            }
                            .foregroundStyle(SR.bg)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(SR.textPrimary, in: .rect(cornerRadius: 10))
                            .fixedSize()
                            .position(x: min(max((range.0 + range.1) / 2, 85), w - 85), y: -22)
                        }
                    }
                }
                .frame(height: 12)
                HStack {
                    Text(verbatim: hm(s.start))
                    Spacer()
                    Text(verbatim: asleep ? wake + (timeLeft ? left : "") : headline)
                        .foregroundStyle(SR.sleep)
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(SR.textSecondary)
            }
            SR.divider.frame(height: 1)
            stats
        }
        .padding(12)
        .background(SR.sleep.opacity(asleep ? 0.2 : 0.1), in: .rect(cornerRadius: 16))
        .background(SR.surfaceAlt, in: .rect(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(SR.sleep.opacity(asleep ? 0.5 : 0.25), lineWidth: 1))
    }

    /// Today · Night · Naps, as three labelled columns.
    private var stats: some View {
        HStack(spacing: 0) {
            stat(tr("Today", "Idag"), totalText, tint: SR.sleep)
            SR.divider.frame(width: 1, height: 30)
            stat(tr("Night", "Natt"), nightText, tint: SR.textPrimary)
            SR.divider.frame(width: 1, height: 30)
            stat(napCountText, napText, tint: SR.textPrimary)
        }
    }

    private func stat(_ label: String, _ value: String, tint: Color) -> some View {
        VStack(spacing: 1) {
            Text(verbatim: value).font(.subheadline.weight(.bold)).monospacedDigit().foregroundStyle(tint)
            Text(verbatim: label).font(.caption2).foregroundStyle(SR.textSecondary)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity)
    }

    // MARK: D · 24-hour strip

    /// D: the day as the Sleep plan draws it (SWF-72), small: night and naps logged, the running
    /// sleep, what's predicted dashed, a now line. The next window sits on the top line.
    private var stripCard: some View {
        let s = TSDay.stretch(state)
        let now = TSDay.now(state)
        let predicted: [(Int, Int)] =
            asleep ? [(now, 1440)] : [(s.windowStart, s.windowEnd + 10), (20 * 60, 1440)]
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(statusLine(statusText, elapsedText, primary: SR.textPrimary, secondary: SR.textSecondary))
                Spacer(minLength: 0)
                Text(
                    verbatim: asleep
                        ? tr("Wake \(windowText)", "Vaknar \(windowText)")
                        : tr("Nap \(windowText)", "Tupplur \(windowText)")
                )
                .font(.footnote.weight(.semibold)).foregroundStyle(SR.sleep)
                chevron
            }
            .lineLimit(1)
            VStack(spacing: 4) {
                GeometryReader { proxy in
                    let w = proxy.size.width
                    let x = { (minute: Int) in w * Double(minute) / 1440 }
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.06))
                        block(x(0), x(TSDay.nightEnd), SR.night)
                        ForEach(Array(TSDay.doneNaps(state).enumerated()), id: \.offset) { _, nap in
                            block(x(nap.start), x(nap.end), SR.sleep)
                        }
                        if asleep { block(x(s.start), x(now), SR.night) }
                        ForEach(Array(predicted.enumerated()), id: \.offset) { _, p in
                            RoundedRectangle(cornerRadius: 3)
                                .strokeBorder(SR.sleep.opacity(0.8), style: StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
                                .frame(width: x(p.1) - x(p.0)).offset(x: x(p.0))
                        }
                        Rectangle().fill(SR.textPrimary).frame(width: 2, height: 30).offset(x: x(now) - 1)
                    }
                }
                .frame(height: 24)
                HStack {
                    ForEach(["00", "06", "12", "18", "24"], id: \.self) { hour in
                        Text(verbatim: hour)
                        if hour != "24" { Spacer() }
                    }
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(SR.textTertiary)
            }
            SR.divider.frame(height: 1)
            stats
        }
        .padding(12)
        .background(SR.surfaceAlt, in: .rect(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(SR.sleep.opacity(0.3), lineWidth: 1))
    }

    private func block(_ from: CGFloat, _ to: CGFloat, _ color: Color) -> some View {
        RoundedRectangle(cornerRadius: 3).fill(color).frame(width: max(2, to - from)).offset(x: from)
    }

    // MARK: Day switcher, timeline, quick actions (context only)

    private var daySwitcher: some View {
        HStack(spacing: 6) {
            Text(verbatim: tr("Today, Dec 12", "Idag, 12 dec.")).font(.headline).foregroundStyle(SR.textPrimary)
            Image(systemName: "calendar").font(.subheadline.weight(.semibold)).foregroundStyle(SR.textSecondary)
                .frame(width: 30, height: 26)
            Spacer()
            Image(systemName: "chevron.left").font(.body.weight(.semibold)).foregroundStyle(SR.textSecondary)
                .frame(width: 36, height: 30)
            Image(systemName: "chevron.right").font(.body.weight(.semibold)).foregroundStyle(SR.textDisabled)
                .frame(width: 36, height: 30)
        }
        .padding(.top, 2)
    }

    private var events: [(time: String, kind: Sample.Kind, text: String, sub: String?, live: Bool)] {
        let past: [(String, Sample.Kind, String, String?, Bool)] = [
            ("20:40", .breastfeed, tr("12 min · L12/R0", "12 min · V12/H0"), tr("until 20:52", "till 20:52"), false),
            ("19:05", .sleep, "30 min", tr("until 19:35", "till 19:35"), false),
            ("17:15", .sleep, "30 min", tr("until 17:45", "till 17:45"), false),
            ("15:30", .breastfeed, tr("8 min · L8/R0", "8 min · V8/H0"), tr("until 15:38", "till 15:38"), false),
            ("14:20", .sleep, "30 min", tr("until 14:50", "till 14:50"), false),
            ("12:50", .breastfeed, tr("7 min · R4/L3", "7 min · H4/V3"), tr("until 12:57", "till 12:57"), false),
            ("11:10", .sleep, dur(85), tr("until 12:35", "till 12:35"), false),
        ]
        let rows = past.map { (time: $0.0, kind: $0.1, text: $0.2, sub: $0.3, live: $0.4) }
        return asleep
            ? [(time: "21:02", kind: .sleep, text: "45 min", sub: nil, live: true)] + rows
            : rows.filter { $0.time < "16:05" }
    }

    private var timeline: some View {
        VStack(spacing: 0) {
            ForEach(Array(events.enumerated()), id: \.offset) { _, event in
                HStack(spacing: 10) {
                    Text(verbatim: event.time).font(.footnote.weight(.medium)).monospacedDigit()
                        .foregroundStyle(SR.textSecondary).frame(width: 40, alignment: .trailing)
                    SRKindIcon(kind: event.kind, size: 11).foregroundStyle(SR.bg)
                        .frame(width: 24, height: 24).background(event.kind.srTint, in: .circle)
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 6) {
                            Text(verbatim: event.text).font(.subheadline.weight(.semibold))
                                .foregroundStyle(SR.textPrimary)
                            if event.live {
                                Text(verbatim: tr("LIVE", "PÅGÅR")).font(.caption2.weight(.heavy)).foregroundStyle(
                                    SR.bg
                                )
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .background(event.kind.srTint, in: .capsule)
                            }
                        }
                        if let sub = event.sub { Text(verbatim: sub).font(.caption2).foregroundStyle(SR.textSecondary) }
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                    Text(verbatim: "A").font(.caption2.weight(.bold)).foregroundStyle(SR.textSecondary)
                        .background(Circle().fill(SR.surfaceAlt).frame(width: 20, height: 20)).frame(width: 20)
                }
                .frame(minHeight: 38)
            }
        }
        .background(alignment: .leading) {
            Rectangle().fill(Color.white.opacity(0.12)).frame(width: 2)
                .padding(.vertical, 19).padding(.leading, 40 + 10 + 11)
        }
    }

    private var quickActions: some View {
        let kinds: [Sample.Kind] = [.sleep, .breastfeed, .bottle, .vitaminD]
        return GlassEffectContainer {
            HStack(spacing: 0) {
                ForEach(kinds, id: \.self) { kind in
                    let live = kind == .sleep && asleep
                    SRKindIcon(kind: kind, size: 18, filled: false)
                        .foregroundStyle(live ? SR.bg : kind.srTint.opacity(kind == .vitaminD ? 0.4 : 1))
                        .frame(width: 36, height: 36)
                        .background(live ? SR.sleep : .clear, in: .circle)
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
            }
            .padding(.horizontal, 8)
            .glassEffect(.regular.interactive(), in: .capsule)
        }
        .padding(.horizontal, 36)
        .padding(.bottom, 4)
    }
}

/// Icon and text tight together, the icon a step smaller.
private struct TSCompactLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}
