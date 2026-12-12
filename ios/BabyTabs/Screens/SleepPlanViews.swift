import BabyTabsCore
import SwiftUI

/// The rest of today: remaining naps, bedtime, and how sure the model is.
struct SleepPlanSheet: View {
    let prediction: SleepPrediction
    let format: TodayFormat
    /// Today's sleep so far, from the Today screen; its night/nap split shows once there is any.
    var todaySleep: DailyTotals?
    /// A leap under way or close, while development is tracked (SWF-71).
    var leapNote: SleepPlanLeapNote?
    let done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Sleep plan").font(Theme.Fonts.hero).foregroundStyle(Theme.Colors.textPrimary)
                Spacer()
                Button("Done", action: done)
                    .buttonStyle(TextActionStyle())
                    .accessibilityIdentifier("sleepPlanDone")
            }
            VStack(spacing: 0) {
                ForEach(format.sleepPlanLines(prediction), id: \.id) { row($0) }
            }
            .background(Theme.Colors.surfaceAlt, in: .rect(cornerRadius: 16))

            if let split = format.sleepPlanTodaySplit(todaySleep) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Today so far").font(Theme.Fonts.caption).foregroundStyle(Theme.Colors.textSecondary)
                    Spacer()
                    Text(verbatim: split)
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(Theme.Colors.textPrimary)
                        .multilineTextAlignment(.trailing)
                }
                .padding(.horizontal, 12)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("sleepPlanTodaySplit")
            }

            if let leapNote {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "sparkles")
                        .font(.footnote)
                        .foregroundStyle(Theme.Colors.sage)
                        .accessibilityHidden(true)
                    Text(verbatim: format.sleepPlanLeapNote(leapNote))
                        .font(Theme.Fonts.meta)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.Colors.sage.opacity(0.1), in: .rect(cornerRadius: 14))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("sleepPlanLeapNote")
            }

            HStack(spacing: 0) {
                stat("Confidence", format.confidence(prediction.confidence), id: "sleepPlanConfidence")
                stat("Logs", format.sampleDays(prediction.sampleDays), id: "sleepPlanSampleDays")
                stat("Accuracy", format.accuracy(prediction.rollingMaeMinutes), id: "sleepPlanAccuracy")
            }
            .padding(.vertical, 9)
            .background(Theme.Colors.surfaceAlt, in: .rect(cornerRadius: 16))

            VStack(alignment: .leading, spacing: 4) {
                Text("How this works").font(Theme.Fonts.caption).foregroundStyle(Theme.Colors.textSecondary)
                Text(verbatim: format.sleepReason(prediction.adjustmentReasons))
                    .font(Theme.Fonts.row).foregroundStyle(Theme.Colors.textPrimary)
                Text(
                    "Calculated on this phone from the sleeps you log: a sleep-pressure model (the two-process model of sleep) fitted to the last 60 days, starting from published infant sleep norms for this age. Times are typical windows, not rules."
                )
                .font(Theme.Fonts.meta).foregroundStyle(Theme.Colors.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sleepPlanSheet")
    }

    private func row(_ line: SleepPlanLine) -> some View {
        HStack(spacing: 12) {
            Image(systemName: line.symbol)
                .font(.subheadline)
                .foregroundStyle(EventKind.sleep.tint)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: line.title).font(Theme.Fonts.caption).foregroundStyle(Theme.Colors.textSecondary)
                if let detail = line.detail {
                    Text(verbatim: detail).font(Theme.Fonts.meta).foregroundStyle(Theme.Colors.textTertiary)
                }
            }
            Spacer()
            Text(verbatim: line.value).font(Theme.Fonts.tileValue).monospacedDigit().foregroundStyle(
                Theme.Colors.textPrimary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(line.id)
    }

    private func stat(_ label: LocalizedStringKey, _ value: String, id: String) -> some View {
        VStack(spacing: 0) {
            Text(verbatim: value)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(EventKind.sleep.tint)
                .minimumScaleFactor(0.7)
            Text(label).font(.caption2).foregroundStyle(Theme.Colors.textSecondary)
        }
        .lineLimit(1)
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(id)
    }
}
