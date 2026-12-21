import BabyTabsCore
import SwiftUI

/// The rest of today: the 24-hour day, remaining naps, bedtime, the parent's steer (SWF-72) and
/// how sure the model is.
struct SleepPlanSheet: View {
    let prediction: SleepPrediction
    let format: TodayFormat
    /// Today's sleeps, the plan preference and the previews.
    let store: TodayStore
    let now: Date
    /// Today's sleep so far, from the Today screen; its night/nap split shows once there is any.
    var todaySleep: DailyTotals?
    /// A leap under way or close, while development is tracked (SWF-71).
    var leapNote: SleepPlanLeapNote?
    let done: () -> Void

    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Off each time the sheet opens (D6).
    @State private var comparing = false
    @State private var alternativePlan: SleepPrediction?
    @State private var whatIfOffset: Int?
    @State private var whatIf: SleepWhatIf?

    private var overrides: SleepPlanOverrides { store.planOverrides }
    private var alternative: SleepPlanOverrides? {
        SleepPlanCompare.alternative(to: overrides, prediction: prediction)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Sleep plan").font(Theme.Fonts.hero).foregroundStyle(Theme.Colors.textPrimary)
                Spacer()
                Button("Done", action: done)
                    .buttonStyle(TextActionStyle())
                    .accessibilityIdentifier("sleepPlanDone")
            }
            dayCard

            VStack(spacing: 0) {
                ForEach(format.sleepPlanLines(prediction), id: \.id) { row($0) }
            }
            .background(Theme.Colors.surfaceAlt, in: .rect(cornerRadius: Theme.Radius.card))

            if let alternative { compareCard(alternative) }
            if prediction.state == .asleep { whatIfCard }
            controlsCard

            if let leapNote {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "sparkles")
                        .font(Theme.Fonts.rowTime)
                        .foregroundStyle(Theme.Colors.sage)
                        .accessibilityHidden(true)
                    Text(verbatim: format.sleepPlanLeapNote(leapNote))
                        .font(Theme.Fonts.meta)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.Colors.sage.opacity(0.1), in: .rect(cornerRadius: Theme.Radius.card))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("sleepPlanLeapNote")
            }

            HStack(spacing: 0) {
                stat("Confidence", format.confidence(prediction.confidence), id: "sleepPlanConfidence")
                stat("Logs", format.sampleDays(prediction.sampleDays), id: "sleepPlanSampleDays")
                stat("Accuracy", format.accuracy(prediction.rollingMaeMinutes), id: "sleepPlanAccuracy")
            }
            .padding(.vertical, 9)
            .background(Theme.Colors.surfaceAlt, in: .rect(cornerRadius: Theme.Radius.card))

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
        // Each preview predicts once per input, not on every render (spec constraint: < 50 ms a call).
        .task(id: CompareInput(on: comparing, alternative: alternative, generatedAt: prediction.generatedAt)) {
            alternativePlan = comparing ? alternative.flatMap(store.previewPlan) : nil
        }
        .task(id: WhatIfInput(offset: whatIfOffset, generatedAt: prediction.generatedAt, overrides: overrides)) {
            whatIf = whatIfOffset.flatMap(store.whatIf(offsetMinutes:))
        }
    }

    private struct CompareInput: Equatable {
        let on: Bool
        let alternative: SleepPlanOverrides?
        let generatedAt: Date
    }

    private struct WhatIfInput: Equatable {
        let offset: Int?
        let generatedAt: Date
        let overrides: SleepPlanOverrides
    }

    private func blocks(_ plan: SleepPrediction) -> [DayBlock] {
        SleepDayMap.blocks(sleeps: store.predictionSleeps, prediction: plan, now: now, nightWindow: store.nightWindow)
    }

    // MARK: Day

    private var dayCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            DayStrip(blocks: blocks(prediction), now: SleepDayMap.minute(now, now: now))
                .accessibilityElement()
                .accessibilityLabel(Text(verbatim: format.sleepPlanDayLabel(prediction, todaySleep: todaySleep)))
                .accessibilityIdentifier("sleepPlanDayStrip")
            DayStripLegend()
            if let split = format.sleepPlanTodaySplit(todaySleep) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Today so far").font(Theme.Fonts.caption).foregroundStyle(palette.textSecondary)
                    Spacer()
                    Text(verbatim: split)
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(palette.textPrimary)
                        .multilineTextAlignment(.trailing)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("sleepPlanTodaySplit")
            }
        }
        .padding(12)
        .background(palette.surface, in: .rect(cornerRadius: Theme.Radius.card))
    }

    // MARK: Compare

    private func compareCard(_ alternative: SleepPlanOverrides) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: $comparing) {
                Text("Compare").font(Theme.Fonts.caption).foregroundStyle(palette.textPrimary)
            }
            .tint(EventKind.sleep.tint)
            .accessibilityIdentifier("sleepPlanCompareToggle")
            if comparing {
                compareRow(overrides, plan: prediction, showsAxis: false)
                if let alternativePlan {
                    compareRow(alternative, plan: alternativePlan, showsAxis: true)
                    Button("Use this") {
                        Task { await store.setPlanOverrides(alternative) }
                    }
                    .buttonStyle(TextActionStyle())
                    .accessibilityIdentifier("sleepPlanCompareUse")
                }
            }
        }
        .padding(12)
        .background(palette.surface, in: .rect(cornerRadius: Theme.Radius.card))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sleepPlanCompare")
    }

    private func compareRow(_ overrides: SleepPlanOverrides, plan: SleepPrediction, showsAxis: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: format.comparePlanTitle(overrides, planned: plan.plannedNapsToday))
                    .font(Theme.Fonts.rowTime.weight(.bold)).foregroundStyle(EventKind.sleep.tint)
                Text(verbatim: format.comparePlanSummary(SleepPlanCompare.summary(plan)))
                    .font(Theme.Fonts.meta).foregroundStyle(palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            DayStrip(blocks: blocks(plan), now: SleepDayMap.minute(now, now: now), height: 26, showsAxis: showsAxis)
                .accessibilityHidden(true)
        }
    }

    // MARK: What if

    private var whatIfCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("What if \(store.selectedBaby?.name ?? "") wakes…")
                .font(Theme.Fonts.caption).foregroundStyle(palette.textPrimary)
            HStack(spacing: 8) {
                ForEach(SleepWhatIf.offsets, id: \.self) { offset in
                    let selected = whatIfOffset == offset
                    Button {
                        whatIfOffset = selected ? nil : offset
                    } label: {
                        Group {
                            if offset == 0 { Text("now") } else { Text(verbatim: "+\(offset)m") }
                        }
                        .font(Theme.Fonts.rowTime.weight(.semibold))
                        .foregroundStyle(selected ? palette.bg : EventKind.sleep.tint)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(selected ? EventKind.sleep.tint : EventKind.sleep.tint.opacity(0.14), in: .capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("sleepPlanWhatIf-\(offset)")
                }
            }
            if let whatIf {
                VStack(spacing: 0) {
                    ForEach(format.whatIfLines(whatIf), id: \.id) { row($0) }
                }
                .background(Theme.Colors.surfaceAlt, in: .rect(cornerRadius: Theme.Radius.card))
                Text("A preview only. Nothing is logged until you stop the sleep.")
                    .font(Theme.Fonts.meta).foregroundStyle(palette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .background(palette.surface, in: .rect(cornerRadius: Theme.Radius.card))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sleepPlanWhatIf")
    }

    // MARK: Controls

    private var controlsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Naps per day").font(Theme.Fonts.caption).foregroundStyle(palette.textPrimary)
            Picker(
                "Naps per day",
                selection: Binding(
                    get: { overrides.napCount },
                    set: { count in apply(SleepPlanOverrides(napCount: count, bedtimeMinute: overrides.bedtimeMinute)) }
                )
            ) {
                Text("Auto").tag(Int?.none)
                ForEach(Array(SleepPlanOverrides.napCounts), id: \.self) { Text(verbatim: "\($0)").tag(Int?.some($0)) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("sleepPlanNapCount")
            if let note = format.napCountAdjustedNote(prediction, wanted: overrides.napCount) {
                Text(verbatim: note)
                    .font(Theme.Fonts.meta).foregroundStyle(palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("sleepPlanNapCountAdjusted")
            }
            palette.divider.frame(height: 1)
            ViewThatFits(in: .horizontal) {
                HStack {
                    Text("Target bedtime").font(Theme.Fonts.caption).foregroundStyle(palette.textPrimary)
                    Spacer()
                    bedtimeMenu
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Target bedtime").font(Theme.Fonts.caption).foregroundStyle(palette.textPrimary)
                    bedtimeMenu
                }
            }
        }
        .padding(12)
        .background(Theme.Colors.surfaceAlt, in: .rect(cornerRadius: Theme.Radius.card))
    }

    private var bedtimeRange: ClosedRange<Int> { SleepPlanOverrides.bedtimeRange(for: store.nightWindow) }

    private var bedtimeMenu: some View {
        Menu {
            Picker(
                "Target bedtime",
                selection: Binding(
                    get: { overrides.bedtimeMinute },
                    set: { minute in apply(SleepPlanOverrides(napCount: overrides.napCount, bedtimeMinute: minute)) }
                )
            ) {
                Text("Auto").tag(Int?.none)
                ForEach(
                    Array(
                        stride(
                            from: bedtimeRange.lowerBound, through: bedtimeRange.upperBound,
                            by: SleepPlanOverrides.bedtimeStep)),
                    id: \.self
                ) { Text(verbatim: TodayFormat.clockMinute($0)).tag(Int?.some($0)) }
            }
            .pickerStyle(.inline)
        } label: {
            Text(
                verbatim: format.bedtimeTargetValue(
                    overrides.bedtimeMinute, auto: prediction.projectedBedtime?.pointEstimate)
            )
            .font(Theme.Fonts.row).monospacedDigit()
            .foregroundStyle(palette.textPrimary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(palette.textPrimary.opacity(0.1), in: .rect(cornerRadius: 8))
        }
        .accessibilityLabel(Text("Target bedtime"))
        .accessibilityValue(
            Text(
                verbatim: format.bedtimeTargetValue(
                    overrides.bedtimeMinute, auto: prediction.projectedBedtime?.pointEstimate))
        )
        .accessibilityIdentifier("sleepPlanBedtimeTarget")
    }

    private func apply(_ new: SleepPlanOverrides) {
        Task { await store.setPlanOverrides(new) }
    }

    private func row(_ line: SleepPlanLine) -> some View {
        // At accessibility sizes the value moves under the title, so the title gets the full width
        // and "Läggdags" never hyphenates beside a long time range.
        let stacked = typeSize.isAccessibilitySize
        let value = Text(verbatim: line.value).font(Theme.Fonts.tileValue).monospacedDigit().foregroundStyle(
            Theme.Colors.textPrimary)
        return HStack(alignment: stacked ? .top : .center, spacing: 12) {
            Image(systemName: line.symbol)
                .font(Theme.Fonts.row)
                .foregroundStyle(EventKind.sleep.tint)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: line.title).font(Theme.Fonts.caption).foregroundStyle(Theme.Colors.textSecondary)
                if let detail = line.detail {
                    Text(verbatim: detail).font(Theme.Fonts.meta).foregroundStyle(Theme.Colors.textTertiary)
                }
                if stacked, !line.value.isEmpty { value }
            }
            .frame(maxWidth: stacked ? .infinity : nil, alignment: .leading)
            if !stacked {
                Spacer()
                value
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(line.id)
    }

    private func stat(_ label: LocalizedStringKey, _ value: String, id: String) -> some View {
        VStack(spacing: 0) {
            Text(verbatim: value)
                .font(Theme.Fonts.row.weight(.bold))
                .foregroundStyle(EventKind.sleep.tint)
                .minimumScaleFactor(0.7)
            Text(label).font(Theme.Fonts.meta).foregroundStyle(Theme.Colors.textSecondary)
        }
        .lineLimit(1)
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(id)
    }
}

/// 00:00–24:00 left to right (SWF-72 D1): solid logged sleeps, dashed translucent predictions,
/// the now cursor. Fixed height at every text size; the axis labels sit outside it.
struct DayStrip: View {
    let blocks: [DayBlock]
    let now: Int
    var height: CGFloat = 34
    var showsAxis = true
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { proxy in
                let scale = proxy.size.width / 1440
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 8).fill(palette.surfaceAlt)
                    ForEach([360, 720, 1080], id: \.self) { tick in
                        Rectangle().fill(palette.divider).frame(width: 1, height: height)
                            .offset(x: CGFloat(tick) * scale)
                    }
                    ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                        let shape = RoundedRectangle(cornerRadius: 5)
                        let color = DayStrip.color(block.kind)
                        Group {
                            if block.predicted {
                                shape.fill(color.opacity(0.22))
                                    .overlay(
                                        shape.strokeBorder(color, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3])))
                            } else {
                                shape.fill(color)
                            }
                        }
                        .frame(width: max(3, CGFloat(block.endMinute - block.startMinute) * scale), height: height - 8)
                        .offset(x: CGFloat(block.startMinute) * scale, y: 4)
                    }
                    Capsule().fill(palette.textPrimary).frame(width: 2, height: height + 8)
                        .offset(x: CGFloat(now) * scale - 1, y: -4)
                }
            }
            .frame(height: height)
            if showsAxis {
                HStack {
                    ForEach(["00", "06", "12", "18", "24"], id: \.self) { label in
                        Text(verbatim: label).font(Theme.Fonts.meta).monospacedDigit().foregroundStyle(
                            palette.textTertiary)
                        if label != "24" { Spacer() }
                    }
                }
                .accessibilityHidden(true)
            }
        }
    }

    static func color(_ kind: SleepKind) -> Color { kind == .night ? Theme.Colors.sleepNight : Theme.Colors.sleep }
}

/// Night, nap, predicted and now; wraps at large text sizes.
private struct DayStripLegend: View {
    @Environment(\.palette) private var palette

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { items }
            VStack(alignment: .leading, spacing: 4) { items }
        }
        .font(Theme.Fonts.meta)
        .foregroundStyle(palette.textSecondary)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var items: some View {
        swatch(DayStrip.color(.night), "Night")
        swatch(DayStrip.color(.nap), "Nap")
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 3).fill(Theme.Colors.sleep.opacity(0.22))
                .overlay(
                    RoundedRectangle(cornerRadius: 3).strokeBorder(
                        Theme.Colors.sleep, style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                )
                .frame(width: 14, height: 10)
            Text("Predicted")
        }
        HStack(spacing: 4) {
            Capsule().fill(palette.textPrimary).frame(width: 2, height: 11)
            Text("Now")
        }
    }

    private func swatch(_ color: Color, _ label: LocalizedStringKey) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 14, height: 10)
            Text(label)
        }
    }
}
