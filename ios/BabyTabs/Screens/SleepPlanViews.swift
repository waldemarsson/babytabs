import SwiftUI

/// The rest of today: remaining naps, bedtime, and how sure the model is.
struct SleepPlanSheet: View {
    let prediction: SleepPrediction
    let format: TodayFormat
    let done: () -> Void

    private var naps: [PredictedNap] { (prediction.nextNap.map { [$0] } ?? []) + prediction.remainingNaps }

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
                // Night sleep and a night waking both lead with the morning wake.
                if let since = prediction.noSleepSince {
                    row("No sleep logged since \(TodayFormat.clockTime(since))", "", symbol: "moon.zzz", id: "sleepPlanNoSleepSince")
                }
                if let wake = prediction.expectedWake {
                    row(prediction.state == .asleep ? "Expected wake" : "Morning wake", format.timeWindow(wake.windowStart, wake.windowEnd), symbol: "sun.horizon", id: "sleepPlanWake")
                }
                ForEach(Array(naps.enumerated()), id: \.offset) { index, nap in
                    row(index == 0 && prediction.state == .awake ? "Next nap" : "Later nap",
                        format.timeWindow(nap.windowStart, nap.windowEnd),
                        detail: Text("Length \(format.napLength(nap))"), symbol: "moon.zzz", id: "sleepPlanNap-\(index)")
                }
                if naps.isEmpty && prediction.state == .awake && prediction.expectedWake == nil && prediction.noSleepSince == nil {
                    row("No more naps today", "", symbol: "moon.zzz", id: "sleepPlanNoNaps")
                }
                if let bed = prediction.projectedBedtime {
                    row("Bedtime", format.timeWindow(bed.windowStart, bed.windowEnd), symbol: "bed.double", id: "sleepPlanBedtime")
                }
            }
            .background(Theme.Colors.surfaceAlt, in: .rect(cornerRadius: 16))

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
                Text("Calculated on this phone from the sleeps you log: a sleep-pressure model (the two-process model of sleep) fitted to the last 60 days, starting from published infant sleep norms for this age. Times are typical windows, not rules.")
                    .font(Theme.Fonts.meta).foregroundStyle(Theme.Colors.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sleepPlanSheet")
    }

    private func row(_ title: LocalizedStringKey, _ value: String, detail: Text? = nil, symbol: String, id: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.subheadline)
                .foregroundStyle(EventKind.sleep.tint)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(Theme.Fonts.caption).foregroundStyle(Theme.Colors.textSecondary)
                if let detail {
                    detail.font(Theme.Fonts.meta).foregroundStyle(Theme.Colors.textTertiary)
                }
            }
            Spacer()
            Text(verbatim: value).font(Theme.Fonts.tileValue).monospacedDigit().foregroundStyle(Theme.Colors.textPrimary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(id)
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
