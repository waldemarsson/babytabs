import BabyTabsCore
import SwiftUI
import UIKit

/// Today's Sleep card (SWF-174): the next sleep and the time awake side by side (asleep, the time asleep
/// and the usual wake time), a track from the stretch's start to the end of the predicted window, and the
/// day's sleep in three columns. Purple while the baby sleeps, neutral while awake. A quick tap opens the card's
/// destination; press-and-hold on the track shows what each section is.
struct SleepCard: View {
    let columns: [SleepColumn]
    /// nil: no usable prediction, so no track and one column.
    let track: SleepTrack?
    /// nil: Sleep isn't tracked or nothing was slept this day.
    let stats: [SleepStat]?
    let asleep: Bool
    let action: SleepCardAction
    let format: TodayFormat
    let open: () -> Void
    @Environment(\.palette) private var palette

    private var secondary: Color { asleep ? palette.onSleepCard : palette.textSecondary }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if let track { SleepTrackView(track: track, format: format) }
            if let stats {
                palette.divider.frame(height: 1)
                statsRow(stats)
            }
        }
        .padding(14)
        .background(asleep ? palette.sleepCard : palette.surfaceAlt, in: .rect(cornerRadius: Theme.Radius.card))
        // Not a Button: that would merge the track into one element for VoiceOver and XCUITest.
        .contentShape(.rect)
        .onTapGesture { if action != .none { open() } }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sleepCard")
    }

    // MARK: Header

    /// Both columns in the same size: the large one, a smaller one when they don't fit side by side
    /// ("12 h 45 min"), and one above the other at large text sizes.
    private var header: some View {
        ViewThatFits(in: .horizontal) {
            sideBySide(Theme.Fonts.cardValue)
            sideBySide(Theme.Fonts.screenTitle)
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(columns, id: \.label) { column($0, font: Theme.Fonts.cardValue) }
                }
                Spacer(minLength: 0)
                chevron
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(action == .none ? [] : .isButton)
        .accessibilityHint(hint)
        .accessibilityIdentifier("sleepCardHeader")
    }

    private func sideBySide(_ font: Font) -> some View {
        HStack(alignment: .top, spacing: 16) {
            ForEach(columns, id: \.label) {
                column($0, font: font).fixedSize().frame(maxWidth: .infinity, alignment: .leading)
            }
            chevron
        }
    }

    private func column(_ column: SleepColumn, font: Font) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: column.label)
                .font(Theme.Fonts.rowTime)
                .foregroundStyle(column.isNextSleep ? palette.tint(.sleep) : secondary)
            Text(verbatim: column.value)
                .font(font)
                .monospacedDigit()
                .foregroundStyle(palette.textPrimary)
            Text(verbatim: column.detail)
                .font(Theme.Fonts.rowTime)
                .monospacedDigit()
                .foregroundStyle(secondary)
        }
    }

    @ViewBuilder
    private var chevron: some View {
        if action != .none {
            Image(systemName: "chevron.right")
                .font(Theme.Fonts.note.weight(.semibold))
                .foregroundStyle(secondary)
                .accessibilityHidden(true)
        }
    }

    private var hint: Text {
        switch action {
        case .openSleepPlan: Text("Show sleep plan")
        case .openRunningSleep: Text("Show running sleep")
        case .none: Text(verbatim: "")
        }
    }

    // MARK: Stats

    private func statsRow(_ stats: [SleepStat]) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(stats.enumerated()), id: \.offset) { index, stat in
                if index > 0 { palette.divider.frame(width: 1, height: 30) }
                VStack(spacing: 1) {
                    Text(verbatim: stat.value)
                        .font(Theme.Fonts.row.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(palette.textPrimary)
                    Text(verbatim: stat.label)
                        .font(Theme.Fonts.meta)
                        .foregroundStyle(secondary)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("sleepStat\(stat.kind.rawValue)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sleepCardStats")
    }
}

/// The Sleep card before the first sleep: what to do next, and the way in for a sleep that is over.
struct FirstSleepCard: View {
    let babyName: String
    let predictsNaps: Bool
    let format: TodayFormat
    let logPastSleep: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Sleep").font(Theme.Fonts.rowTime).foregroundStyle(palette.textSecondary)
            Text("No sleep logged").font(Theme.Fonts.screenTitle).foregroundStyle(palette.textPrimary)
            hint.font(Theme.Fonts.row).foregroundStyle(palette.textSecondary)
                .accessibilityLabel(Text(verbatim: hintText))
                .accessibilityIdentifier("firstSleepHint")
            Button(action: logPastSleep) {
                Text("Log a sleep that already ended")
                    .font(Theme.Fonts.tileValue)
                    .foregroundStyle(palette.tint(.sleep))
                    .frame(minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .padding(.bottom, -10)
            .accessibilityIdentifier("logPastSleepLink")
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surfaceAlt, in: .rect(cornerRadius: Theme.Radius.card))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sleepCard")
    }

    private var hintText: String { format.firstSleepHint(babyName, predictsNaps: predictsNaps) }

    /// The bar's buttons have no labels yet (SWF-175), so its moon stands next to the word "Sleep".
    private var hint: Text {
        guard let word = hintText.range(of: format.t("Sleep")) else { return Text(verbatim: hintText) }
        let before = Text(verbatim: String(hintText[..<word.lowerBound]))
        let after = Text(verbatim: String(hintText[word.lowerBound...]))
        return Text("\(before)\(Image(systemName: EventKind.sleep.symbol)) \(after)")
    }
}

/// The track and the bubble over a pressed section.
private struct SleepTrackView: View {
    let track: SleepTrack
    let format: TodayFormat
    @Environment(\.palette) private var palette
    @State private var pressed: SleepTrackSection?
    @State private var width: CGFloat = 0

    private var tint: Color { palette.tint(.sleep) }

    /// The held section, if the track still has it (a live tick can end the wait).
    private var shown: SleepTrackSection? {
        guard let section = pressed ?? Self.previewSection, track.activeSections.contains(section) else { return nil }
        return section
    }

    /// Debug-only `-babytabs-preview-track-section done|wait|window`: captures can't screenshot mid-press.
    private static var previewSection: SleepTrackSection? {
        #if DEBUG
        switch UserDefaults.standard.string(forKey: "babytabs-preview-track-section") {
        case "done": return .done
        case "wait": return .wait
        case "window": return .window
        default: return nil
        }
        #else
        return nil
        #endif
    }

    var body: some View {
        bar
            // Above the track, never over it: the bubble's bottom sits a gap above the track's top.
            .overlay(alignment: .topLeading) {
                if let shown { bubble(shown) }
            }
            .sensoryFeedback(.selection, trigger: pressed) { _, new in new != nil }
    }

    private func x(_ fraction: Double) -> CGFloat { width * fraction }

    private var bar: some View {
        Capsule().fill(palette.textPrimary.opacity(0.08))
            .frame(height: 12)
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) {
                $0.size.width
            } action: {
                width = $0
            }
            // Drawn over the base, so the outline (6 pt wider than the track when it wraps all of it)
            // can't widen the measured track and feed back into its own width.
            .overlay(alignment: .leading) {
                ZStack(alignment: .leading) {
                    if track.windowEnd > track.windowStart {
                        Capsule().fill(tint.opacity(track.asleep ? 0.35 : 1))
                            .frame(width: width - x(track.windowStartFraction))
                            .offset(x: x(track.windowStartFraction))
                    }
                    // Awake, the grey stops where the window starts, so the window stays purple.
                    Capsule().fill(track.asleep ? tint : palette.awake)
                        .frame(
                            width: max(
                                8,
                                x(track.asleep ? track.nowFraction : min(track.nowFraction, track.windowStartFraction)))
                        )
                    Capsule().fill(palette.textPrimary)
                        .frame(width: 4, height: 20)
                        .offset(x: min(max(x(track.nowFraction), 2), max(2, width - 2)) - 2)
                    if let shown, let frame = track.outlineFrame(shown, width: width) {
                        Capsule().strokeBorder(palette.textPrimary, lineWidth: 2)
                            .frame(width: frame.width, height: 18)
                            .offset(x: frame.x)
                    }
                }
            }
            // A 44 pt touch target around the 12 pt track, without changing the layout.
            .padding(.vertical, 16)
            .contentShape(.rect)
            .gesture(
                TrackPress { location in
                    pressed = location.flatMap { track.section(atX: $0, width: width) }
                }
            )
            .padding(.vertical, -16)
            .accessibilityElement()
            .accessibilityLabel(Text(verbatim: format.sleepTrackSummary(track)))
            .accessibilityIdentifier("sleepTrack")
    }

    private func bubble(_ section: SleepTrackSection) -> some View {
        let callout = format.sleepTrackCallout(track, section)
        let span = track.outline(section)
        let middle = x((span.lowerBound + span.upperBound) / 2)
        let trackWidth = max(0, width)
        return VStack(spacing: 0) {
            Text(verbatim: callout.title).font(Theme.Fonts.micro)
            Text(verbatim: callout.range).font(Theme.Fonts.meta).monospacedDigit()
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(palette.bg)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(palette.textPrimary, in: .rect(cornerRadius: 10))
        .alignmentGuide(.leading) { d in
            // Centered over the section, kept inside the track by the bubble's measured width.
            let center = min(max(middle, d.width / 2), max(d.width / 2, trackWidth - d.width / 2))
            return d.width / 2 - center
        }
        // Proposing the track's width wraps a long bubble (Swedish, large text) instead of widening
        // it; a zero-height frame at the track's top grows it upward, whatever its height.
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: trackWidth, height: 0, alignment: .bottomLeading)
        .offset(y: -8)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("sleepTrackCallout")
    }
}

/// Press-and-hold that reports the finger's x from the moment it begins (no movement needed) and
/// nil when it lifts. Quick taps and scrolls fail it, so the card's tap and the ScrollView keep theirs.
private struct TrackPress: UIGestureRecognizerRepresentable {
    let changed: (CGFloat?) -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = 0.2
        recognizer.allowableMovement = 10
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed: changed(context.converter.localLocation.x)
        default: changed(nil)
        }
    }
}
