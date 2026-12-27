import BabyTabsCore
import SwiftUI

/// Today's Sleep card (SWF-174): the next sleep and the time awake side by side (asleep, the time asleep
/// and the usual wake time), and the day's sleep in three columns. Purple while the baby sleeps, neutral
/// while awake. A tap opens the card's destination.
struct SleepCard: View {
    let columns: [SleepColumn]
    /// nil: Sleep isn't tracked or nothing was slept this day.
    let stats: [SleepStat]?
    let asleep: Bool
    let action: SleepCardAction
    let open: () -> Void
    @Environment(\.palette) private var palette

    private var secondary: Color { asleep ? palette.onSleepCard : palette.textSecondary }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if let stats {
                palette.divider.frame(height: 1)
                statsRow(stats)
            }
        }
        .padding(14)
        .background(asleep ? palette.sleepCard : palette.surfaceAlt, in: .rect(cornerRadius: Theme.Radius.card))
        // Not a Button: that would merge the header and the stats into one element for VoiceOver and XCUITest.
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
            Text(verbatim: format.firstSleepHint(babyName, predictsNaps: predictsNaps))
                .font(Theme.Fonts.row)
                .foregroundStyle(palette.textSecondary)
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
}
