import BabyTabsCore
import SwiftUI
import UIKit

/// Today's Sleep card (SWF-78, design C2): the stretch so far, a track from its start to the end of
/// the predicted window, and the day's sleep in three columns. A quick tap opens the card's
/// destination; press-and-hold on the track shows what each section is.
struct SleepCard: View {
    let header: SleepCardHeader
    /// nil: no usable prediction, so no track and no window label.
    let track: SleepTrack?
    /// nil: Sleep isn't tracked or nothing was slept today.
    let stats: [SleepStat]?
    let asleep: Bool
    let action: SleepCardAction
    let format: TodayFormat
    let open: () -> Void
    @Environment(\.palette) private var palette

    private var tint: Color { palette.tint(.sleep) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerRow
            if let track { SleepTrackView(track: track, format: format) }
            if let stats {
                palette.divider.frame(height: 1)
                statsRow(stats)
            }
        }
        .padding(12)
        .background(tint.opacity(asleep ? 0.2 : 0.1), in: .rect(cornerRadius: Theme.Radius.card))
        .background(palette.surfaceAlt, in: .rect(cornerRadius: Theme.Radius.card))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(
                tint.opacity(asleep ? 0.5 : 0.25), lineWidth: 1)
        )
        // Not a Button: that would merge the track into one element for VoiceOver and XCUITest.
        .contentShape(.rect)
        .onTapGesture { if action != .none { open() } }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sleepCard")
    }

    // MARK: Header

    private var headerRow: some View {
        // "since 21:02" drops to its own line rather than truncating (Swedish, large text).
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                status
                Spacer(minLength: 8)
                since
                chevron
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    status
                    Spacer(minLength: 0)
                    chevron
                }
                since
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(action == .none ? [] : .isButton)
        .accessibilityHint(hint)
        .accessibilityIdentifier("sleepCardHeader")
    }

    private var status: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: header.symbol)
                .font(Theme.Fonts.row)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(verbatim: header.status)
                .font(Theme.Fonts.tileValue)
                .foregroundStyle(palette.textPrimary)
            if let elapsed = header.elapsed {
                Text(verbatim: elapsed)
                    .font(Theme.Fonts.hero)
                    .monospacedDigit()
                    .foregroundStyle(palette.textPrimary)
            }
        }
    }

    @ViewBuilder
    private var since: some View {
        if let since = header.since {
            Text(verbatim: since)
                .font(Theme.Fonts.rowTime)
                .foregroundStyle(palette.textSecondary)
        }
    }

    @ViewBuilder
    private var chevron: some View {
        if action != .none {
            Image(systemName: "chevron.right")
                .font(Theme.Fonts.note.weight(.semibold))
                .foregroundStyle(palette.textTertiary)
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
        let ids = ["sleepStatToday", "sleepStatNight", "sleepStatNaps"]
        return HStack(spacing: 0) {
            ForEach(Array(stats.enumerated()), id: \.offset) { index, stat in
                if index > 0 { palette.divider.frame(width: 1, height: 30) }
                VStack(spacing: 1) {
                    Text(verbatim: stat.value)
                        .font(Theme.Fonts.row.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(index == 0 ? tint : palette.textPrimary)
                    Text(verbatim: stat.label)
                        .font(Theme.Fonts.meta)
                        .foregroundStyle(palette.textSecondary)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(ids[index])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sleepCardStats")
    }
}

/// The track, its start time and window label, and the bubble over a pressed section.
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
        VStack(spacing: 5) {
            bar
            HStack(alignment: .top) {
                Text(verbatim: TodayFormat.clockTime(track.start))
                    .foregroundStyle(palette.textSecondary)
                    .fixedSize()
                Spacer(minLength: 8)
                Text(verbatim: format.sleepTrackLabel(track))
                    .foregroundStyle(tint)
                    .multilineTextAlignment(.trailing)
                    .accessibilityIdentifier("sleepTrackWindowLabel")
            }
            .font(Theme.Fonts.note.weight(.medium))
            .monospacedDigit()
        }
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
                        Capsule().fill(tint.opacity(0.35))
                            .frame(width: width - x(track.windowStartFraction))
                            .offset(x: x(track.windowStartFraction))
                    }
                    Capsule().fill(tint).frame(width: max(8, x(track.nowFraction)))
                    Circle().fill(palette.textPrimary)
                        .overlay(Circle().strokeBorder(tint, lineWidth: 2))
                        .frame(width: 12, height: 12)
                        .offset(x: min(max(x(track.nowFraction), 6), max(6, width - 6)) - 6)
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
