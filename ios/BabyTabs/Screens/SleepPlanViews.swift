import BabyTabsCore
import SwiftUI

/// The Sleep plan: the day so far in three figures and a strip from evening to evening, the rest of
/// today, the parent's steer (SWF-72), and a page on why the times are what they are.
struct SleepPlanSheet: View {
    let prediction: SleepPrediction
    let format: TodayFormat
    /// The strip, the plan preference and What-if.
    let store: TodayStore
    let now: Date
    /// The current day's sleep so far, from the Today screen.
    var daySleep: DaySleep?
    /// A leap under way or close, while development is tracked (SWF-71).
    var leapNote: SleepPlanLeapNote?
    let done: () -> Void

    @Environment(\.palette) private var palette
    @State private var whatIfOffset: Int?
    @State private var whatIf: SleepWhatIf?
    @State private var showingWhy = false

    private var overrides: SleepPlanOverrides { store.planOverrides }

    var body: some View {
        NavigationStack {
            ScrollView {
                plan
                    .padding(.horizontal, Theme.Spacing.screenHorizontal)
                    .padding(.top, 28)
                    .padding(.bottom, 12)
            }
            .background(palette.bg)
            // Hidden here, but it names the way back from the page below.
            .navigationTitle(Text("Sleep plan"))
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $showingWhy) {
                SleepPlanWhyView(prediction: prediction, format: format)
            }
        }
        // It predicts once per input, not on every render (spec constraint: < 50 ms a call).
        .task(id: WhatIfInput(offset: whatIfOffset, generatedAt: prediction.generatedAt, overrides: overrides)) {
            whatIf = whatIfOffset.flatMap(store.whatIf(offsetMinutes:))
        }
    }

    private var plan: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Sleep plan").font(Theme.Fonts.hero).foregroundStyle(palette.textPrimary)
                Spacer()
                Button("Done", action: done)
                    .buttonStyle(TextActionStyle())
                    .accessibilityIdentifier("sleepPlanDone")
            }
            dayCard
            let lines = format.sleepPlanLines(prediction, daySleep: daySleep)
            if !lines.isEmpty {
                heading(Text(verbatim: format.sleepPlanHeading(prediction)))
                    .accessibilityIdentifier("sleepPlanHeading")
                SleepPlanRows(lines: lines)
            }
            if prediction.state == .asleep { whatIfSection }
            heading(Text("Adjust the plan"))
            controlsCard
            if let leapNote { leapCard(leapNote) }
            whyRow
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sleepPlanSheet")
    }

    private struct WhatIfInput: Equatable {
        let offset: Int?
        let generatedAt: Date
        let overrides: SleepPlanOverrides
    }

    private func heading(_ text: Text) -> some View {
        text.font(Theme.Fonts.cardTitle).foregroundStyle(palette.textPrimary)
            .padding(.top, 4)
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: Day

    private var dayCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let daySleep { figures(format.sleepPlanStats(daySleep)) }
            DayStrip(strip: store.sleepPlanStrip(prediction, now: now))
                .accessibilityElement()
                .accessibilityLabel(Text(verbatim: format.sleepPlanDayLabel(prediction, daySleep: daySleep)))
                .accessibilityIdentifier("sleepPlanDayStrip")
            Text("Solid is logged, dashed is expected")
                .font(Theme.Fonts.note).foregroundStyle(palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHidden(true)
        }
        .padding(14)
        .background(palette.surfaceAlt, in: .rect(cornerRadius: Theme.Radius.card))
    }

    /// Side by side, or under each other when they don't fit (large text).
    private func figures(_ stats: [SleepStat]) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 12) {
                ForEach(Array(stats.enumerated()), id: \.offset) { index, stat in
                    if index > 0 { Spacer(minLength: 0) }
                    figure(stat)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(stats.enumerated()), id: \.offset) { figure($0.element) }
            }
        }
    }

    private func figure(_ stat: SleepStat) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: stat.label).font(Theme.Fonts.caption).foregroundStyle(palette.textSecondary)
            Text(verbatim: stat.value).font(Theme.Fonts.cardTitle).monospacedDigit()
                .foregroundStyle(palette.textPrimary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("sleepPlanStat\(stat.kind.rawValue)")
    }

    // MARK: What if

    private var whatIfSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            heading(Text("What if \(store.selectedBaby?.name ?? "") wakes…"))
            HStack(spacing: 8) {
                ForEach(SleepWhatIf.offsets, id: \.self) { offset in
                    let selected = whatIfOffset == offset
                    Button {
                        whatIfOffset = selected ? nil : offset
                    } label: {
                        Text(verbatim: format.whatIfOffset(offset))
                            .font(Theme.Fonts.tileValue)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(selected ? palette.bg : palette.textPrimary)
                            .padding(.horizontal, 8)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(selected ? palette.tint(.sleep) : palette.surfaceAlt, in: .capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("sleepPlanWhatIf-\(offset)")
                }
            }
            if let whatIf {
                SleepPlanRows(lines: format.whatIfLines(whatIf, daySleep: daySleep))
                Text("A preview only. Nothing is logged until you stop the sleep.")
                    .font(Theme.Fonts.note).foregroundStyle(palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sleepPlanWhatIf")
    }

    // MARK: Controls

    private var controlsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Naps per day").font(Theme.Fonts.row).foregroundStyle(palette.textPrimary)
            Picker(
                "Naps per day",
                selection: Binding(
                    get: { overrides.napCount },
                    set: { count in apply(SleepPlanOverrides(napCount: count, bedtimeMinute: overrides.bedtimeMinute)) }
                )
            ) {
                Text(verbatim: format.autoNapCount(store.autoNapCount)).tag(Int?.none)
                ForEach(Array(SleepPlanOverrides.napCounts), id: \.self) { Text(verbatim: "\($0)").tag(Int?.some($0)) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("sleepPlanNapCount")
            if let note = format.napCountAdjustedNote(prediction, wanted: overrides.napCount) {
                Text(verbatim: note)
                    .font(Theme.Fonts.note).foregroundStyle(palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("sleepPlanNapCountAdjusted")
            }
            palette.divider.frame(height: 1)
            HStack {
                Text("Bedtime").font(Theme.Fonts.row).foregroundStyle(palette.textPrimary)
                    .accessibilityHidden(true)
                Spacer()
                bedtimeMenu
            }
        }
        .padding(14)
        .background(palette.surfaceAlt, in: .rect(cornerRadius: Theme.Radius.card))
    }

    private var bedtimeRange: ClosedRange<Int> { SleepPlanOverrides.bedtimeRange(for: store.nightWindow) }

    private var bedtimeValue: String {
        format.bedtimeTargetValue(overrides.bedtimeMinute, auto: prediction.projectedBedtime?.pointEstimate)
    }

    private var bedtimeMenu: some View {
        Menu {
            Picker(
                "Bedtime",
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
            HStack(spacing: 4) {
                Text(verbatim: bedtimeValue).monospacedDigit()
                Image(systemName: "chevron.up.chevron.down").imageScale(.small)
            }
            .font(Theme.Fonts.row)
            .foregroundStyle(palette.textSecondary)
            .padding(.vertical, 5)
            .contentShape(.rect)
        }
        .accessibilityLabel(Text("Bedtime"))
        .accessibilityValue(Text(verbatim: bedtimeValue))
        .accessibilityIdentifier("sleepPlanBedtimeTarget")
    }

    private func apply(_ new: SleepPlanOverrides) {
        Task { await store.setPlanOverrides(new) }
    }

    // MARK: Notes

    private func leapCard(_ note: SleepPlanLeapNote) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "sparkles")
                .font(Theme.Fonts.rowTime)
                .foregroundStyle(palette.sage)
                .accessibilityHidden(true)
            Text(verbatim: format.sleepPlanLeapNote(note))
                .font(Theme.Fonts.meta)
                .foregroundStyle(palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.sage.opacity(0.1), in: .rect(cornerRadius: Theme.Radius.card))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("sleepPlanLeapNote")
    }

    private var whyRow: some View {
        Button {
            showingWhy = true
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Why these times?").font(Theme.Fonts.tileValue).foregroundStyle(palette.textPrimary)
                    Text(verbatim: format.sleepPlanBasis(prediction))
                        .font(Theme.Fonts.note).foregroundStyle(palette.textSecondary)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(Theme.Fonts.note.weight(.semibold))
                    .foregroundStyle(palette.textTertiary)
                    .accessibilityHidden(true)
            }
            .padding(14)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .background(palette.surfaceAlt, in: .rect(cornerRadius: Theme.Radius.card))
        .accessibilityIdentifier("sleepPlanWhy")
    }
}

/// The plan's rows in one card: what and how long on the left, when on the right.
private struct SleepPlanRows: View {
    let lines: [SleepPlanLine]
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
                if index > 0 { palette.divider.frame(height: 1).padding(.horizontal, 14) }
                row(line)
            }
        }
        .background(palette.surfaceAlt, in: .rect(cornerRadius: Theme.Radius.card))
    }

    private func row(_ line: SleepPlanLine) -> some View {
        // At accessibility sizes the value moves under the title, so the title gets the full width
        // and "Läggdags" never hyphenates beside a long time range.
        let stacked = typeSize.isAccessibilitySize
        let value = Text(verbatim: line.value).font(Theme.Fonts.cardTitle).monospacedDigit().foregroundStyle(
            palette.textPrimary)
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: line.title).font(Theme.Fonts.tileValue).foregroundStyle(palette.textPrimary)
                if let detail = line.detail {
                    Text(verbatim: detail).font(Theme.Fonts.note).foregroundStyle(palette.textSecondary)
                }
                if stacked, !line.value.isEmpty { value }
            }
            Spacer(minLength: 0)
            if !stacked { value }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minHeight: 50)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(line.id)
    }
}

/// "Why these times?": the reason, how sure the model is, and how it works.
private struct SleepPlanWhyView: View {
    let prediction: SleepPrediction
    let format: TodayFormat
    @Environment(\.palette) private var palette

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(verbatim: format.sleepReason(prediction.adjustmentReasons))
                    .font(Theme.Fonts.body).foregroundStyle(palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("sleepPlanReason")
                HStack(spacing: 0) {
                    stat("Confidence", format.confidence(prediction.confidence), id: "sleepPlanConfidence")
                    stat("Logs", format.sampleDays(prediction.sampleDays), id: "sleepPlanSampleDays")
                    stat("Accuracy", format.accuracy(prediction.rollingMaeMinutes), id: "sleepPlanAccuracy")
                }
                .padding(.vertical, 9)
                .background(palette.surfaceAlt, in: .rect(cornerRadius: Theme.Radius.card))
                Text("How this works").font(Theme.Fonts.cardTitle).foregroundStyle(palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(
                    "Calculated on this phone from the sleeps you log: a sleep-pressure model (the two-process model of sleep) fitted to the last 60 days, starting from published infant sleep norms for this age. Times are typical windows, not rules."
                )
                .font(Theme.Fonts.row).foregroundStyle(palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.Spacing.screenHorizontal)
            .padding(.vertical, 12)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("sleepPlanWhyPage")
        }
        .background(palette.bg)
        .paletteNavigationTitle(Text("Why these times?"), inline: true)
    }

    private func stat(_ label: LocalizedStringKey, _ value: String, id: String) -> some View {
        VStack(spacing: 0) {
            Text(verbatim: value)
                .font(Theme.Fonts.row.weight(.bold))
                .foregroundStyle(palette.tint(.sleep))
                .minimumScaleFactor(0.7)
            Text(label).font(Theme.Fonts.meta).foregroundStyle(palette.textSecondary)
        }
        .lineLimit(1)
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(id)
    }
}

/// The current day from evening to evening (`SleepPlanStrip`): solid logged sleeps, dashed translucent
/// predictions, the now cursor. Fixed height at every text size; the clock labels sit under it.
struct DayStrip: View {
    let strip: SleepPlanStrip
    @Environment(\.palette) private var palette
    private let height: CGFloat = 38

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { proxy in
                let scale = proxy.size.width / CGFloat(strip.length)
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 8).fill(palette.surfaceNested)
                    ForEach(Array(strip.blocks.enumerated()), id: \.offset) { index, block in
                        self.block(block, isLabelled: index == strip.nightLabelIndex)
                            .frame(
                                width: max(3, CGFloat(block.endMinute - block.startMinute) * scale), height: height - 8
                            )
                            .offset(x: CGFloat(block.startMinute) * scale, y: 4)
                    }
                    Capsule().fill(palette.textPrimary).frame(width: 2, height: height + 8)
                        .offset(x: CGFloat(strip.now) * scale - 1, y: -4)
                }
            }
            .frame(height: height)
            clockLabels
        }
    }

    private func block(_ block: DayBlock, isLabelled: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 5)
        let color = block.kind == .night ? palette.sleepNight : palette.sleepNap
        return shape.fill(color.opacity(block.predicted ? 0.22 : 1))
            .overlay {
                if block.predicted {
                    shape.strokeBorder(color, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                } else if isLabelled {
                    // Nothing where the word doesn't fit.
                    ViewThatFits(in: .horizontal) {
                        Text("Night").font(Theme.Fonts.meta.weight(.semibold)).foregroundStyle(palette.textPrimary)
                            .lineLimit(1).fixedSize().padding(.horizontal, 4)
                        Color.clear
                    }
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                }
            }
    }

    /// Each centered under its hour, the outer ones kept inside the strip.
    private var clockLabels: some View {
        Text(verbatim: "00:00").hidden()
            .frame(maxWidth: .infinity)
            .overlay {
                GeometryReader { proxy in
                    let width = proxy.size.width
                    ZStack(alignment: .topLeading) {
                        Color.clear
                        ForEach(strip.labels, id: \.minute) { label in
                            Text(verbatim: TodayFormat.clockMinute(label.clock))
                                .monospacedDigit()
                                .foregroundStyle(palette.textSecondary)
                                .fixedSize()
                                .alignmentGuide(.leading) { size in
                                    let x = width * CGFloat(label.minute) / CGFloat(strip.length)
                                    return -min(max(0, x - size.width / 2), width - size.width)
                                }
                        }
                    }
                }
            }
            .font(Theme.Fonts.meta)
            // Five clock times in a row: larger ones would run into each other.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}
