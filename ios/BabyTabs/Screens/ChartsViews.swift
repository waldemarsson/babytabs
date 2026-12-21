import BabyTabsCore
import Charts
import SwiftUI

// The Charts screen (PWA `routes/charts/{weight,breastfeeding,sleep}`, `ChartsTabs.svelte`,
// `WeightChart.svelte`, `DailyDurationChart.svelte`) and Log weight (`routes/charts/weight/new`).
// Swift Charts draws; the domains, ticks and labels always come from the scale types, never from
// Swift Charts' automatic ones, so the chart matches the PWA's for the same data.

struct ChartsView: View {
    @Environment(\.palette) private var palette
    let store: TodayStore
    let format: TodayFormat
    let baby: Baby

    @State private var model: ChartsModel
    @State private var loggingWeight = false
    @State private var editingWeight: Weight?

    init(store: TodayStore, format: TodayFormat, baby: Baby) {
        self.store = store
        self.format = format
        self.baby = baby
        _model = State(
            initialValue: ChartsModel(
                session: store.session, babyId: baby.id, birthDate: baby.birthDate, clock: AppClock.now))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ChartsTabs(selection: $model.tab)
                switch model.tab {
                case .weight: weightTab
                case .breastfeeding:
                    HistoryCard(
                        model: model, tab: .breastfeeding, format: format, title: "Breastfeeding (Charts)",
                        tint: palette.tint(.breastfeed),
                        chartLabel: "Breastfeeding minutes per day", error: "Could not load the breastfeeding history.",
                        emptyTitle: "No breastfeeding sessions yet",
                        emptySubtitle: "Completed sessions in this range will show up here as a daily chart.",
                        yAxis: .minutes, yLabel: format.minutesTick
                    )
                case .sleep: SleepTab(model: model, format: format)
                }
            }
            .padding(.horizontal, Theme.Spacing.screenHorizontal)
            .padding(.top, 8)
            .padding(.bottom, 40)
        }
        .background(palette.bg)
        .paletteNavigationTitle(Text("Trends"))
        .toolbar {
            if model.tab == .weight {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add weight", systemImage: "plus") { loggingWeight = true }
                        .accessibilityIdentifier("addWeightButton")
                }
            }
        }
        // A sheet like the log sheets (SWF-27 D1); a weight logged there shows once it closes.
        .sheet(isPresented: $loggingWeight, onDismiss: { Task { await model.loadWeights() } }) {
            LogWeightView(store: store, format: format, baby: baby)
                .fittedSheet()
                .environment(\.palette, palette)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("logWeightSheet")
        }
        .sheet(item: $editingWeight, onDismiss: { Task { await model.loadWeights() } }) { weight in
            EditWeightView(session: store.session, format: format, baby: baby, weight: weight)
                .fittedSheet()
                .environment(\.palette, palette)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("editWeightSheet")
        }
        .onAppear { Task { await model.loadWeights() } }
        .task(id: model.tab) { await model.loadHistory(model.tab) }
        .onChange(of: store.session.syncGeneration) {
            Task {
                await model.loadWeights()
                await model.loadHistory(model.tab)
            }
        }
        .onChange(of: baby.nightWindow) { Task { await model.loadHistory(model.tab) } }
    }

    // MARK: Weight

    @ViewBuilder
    private var weightTab: some View {
        switch model.weights {
        case .loading:
            ProgressView().tint(palette.sage).frame(maxWidth: .infinity).padding(.vertical, 24)
        case .failed(let error):
            ErrorText(error: error)
        case .loaded(let weights) where weights.isEmpty:
            VStack(spacing: 4) {
                Image(systemName: "chart.line.uptrend.xyaxis")
                    .font(.system(size: 30))
                    .foregroundStyle(palette.sage.opacity(0.5))
                    .padding(.bottom, 4)
                Text("No weights yet")
                    .font(Theme.Fonts.cardTitle)
                    .foregroundStyle(palette.textPrimary)
                Text("Log your baby's weight to start tracking growth over time.")
                    .font(Theme.Fonts.secondary)
                    .foregroundStyle(palette.textSecondary)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(22)
            .background(palette.surface, in: .rect(cornerRadius: Theme.Radius.card))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("weightEmptyCard")
        case .loaded(let weights):
            WeightChart(scale: WeightChartScale(weights: weights, language: format.language))
                .padding(16)
                .background(palette.surface, in: .rect(cornerRadius: Theme.Radius.card))
        }
        if case .loaded(let weights) = model.weights, !weights.isEmpty {
            VStack(spacing: 10) {
                ForEach(WeightRow.build(weights)) { row in
                    weightRow(row)
                }
            }
        }
    }

    private func weightRow(_ row: WeightRow) -> some View {
        Button {
            editingWeight = row.weight
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: ChartDate.long(row.weight.measuredOn, language: format.language))
                        .font(Theme.Fonts.row.weight(.semibold))
                        .foregroundStyle(palette.textPrimary)
                    if let age = format.babyAge(birthDate: baby.birthDate, on: row.weight.measuredOn) {
                        Text(verbatim: age)
                            .font(Theme.Fonts.rowTime)
                            .foregroundStyle(palette.textSecondary)
                    }
                }
                Spacer(minLength: 0)
                Text(verbatim: format.grams(row.weight.grams))
                    .font(Theme.Fonts.secondary)
                    .foregroundStyle(palette.textSecondary)
                if let delta = row.deltaGrams {
                    // Peach, not danger: a lighter reading is worth noticing but isn't an error.
                    Text(verbatim: format.weightDelta(delta))
                        .font(Theme.Fonts.secondary.weight(.bold))
                        .foregroundStyle(delta < 0 ? palette.peach : palette.sage)
                        .frame(minWidth: 64, alignment: .trailing)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(palette.surface, in: .rect(cornerRadius: Theme.Radius.card))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("weightRow")
    }
}

/// Weight / Sleep / Breastfeeding as a native segmented control (direction D, B′).
private struct ChartsTabs: View {
    @Binding var selection: ChartsModel.Tab

    var body: some View {
        Picker(selection: $selection) {
            Text("Weight").tag(ChartsModel.Tab.weight).accessibilityIdentifier("chartsTab-weight")
            Text("Sleep").tag(ChartsModel.Tab.sleep).accessibilityIdentifier("chartsTab-sleep")
            Text("Breastfeeding (Charts)").tag(ChartsModel.Tab.breastfeeding).accessibilityIdentifier(
                "chartsTab-breastfeeding")
        } label: {
            Text("Chart type")
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("chartsTabs")
    }
}

/// The y-axis and x-axis labels' look (PWA `.y-label`/`.x-label`, 9.5 px tertiary).
extension View {
    fileprivate func axisLabel(_ palette: Palette) -> some View {
        font(.system(size: 10)).foregroundStyle(palette.textTertiary)
    }
}

private struct WeightChart: View {
    @Environment(\.palette) private var palette
    let scale: WeightChartScale

    var body: some View {
        Chart {
            ForEach(scale.points) { point in
                // A single reading has nothing to connect: a lone dot.
                if scale.points.count > 1 {
                    LineMark(x: .value("Date", point.date), y: .value("Grams", point.grams))
                        .foregroundStyle(palette.sage)
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                }
                PointMark(x: .value("Date", point.date), y: .value("Grams", point.grams))
                    .foregroundStyle(palette.sage)
                    .symbolSize(50)
            }
        }
        .chartXScale(domain: scale.xDomain)
        .chartYScale(domain: scale.yMin...scale.yMax)
        .chartXAxis {
            // The labels are drawn by the overlay below: Swift Charts hides an axis label that
            // overhangs the plot (the last date in Swedish), and the axis would drift from the
            // PWA's. This only reserves their row.
            AxisMarks(values: scale.xTicks.map(\.date)) { _ in
                AxisValueLabel { Text(verbatim: " ").axisLabel(palette) }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geometry in
                if let plotFrame = proxy.plotFrame {
                    let plot = geometry[plotFrame]
                    ForEach(scale.xTicks, id: \.date) { tick in
                        if let x = proxy.position(forX: tick.date) {
                            Text(verbatim: tick.label).axisLabel(palette).fixedSize()
                                .position(x: plot.minX + x, y: plot.maxY + 12)
                        }
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: scale.yTicks) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(palette.divider)
                AxisValueLabel {
                    if let grams = value.as(Double.self) {
                        Text(verbatim: TodayFormat.groupedGrams(Int(grams))).axisLabel(palette)
                    }
                }
            }
        }
        .frame(height: 200)
        .accessibilityLabel(Text("Weight over time"))
        .accessibilityIdentifier("weightChart")
    }
}

/// A breastfeeding or sleep history card: title, 7/30/90 range pills, then its state.
private struct HistoryCard: View {
    @Environment(\.palette) private var palette
    let model: ChartsModel
    let tab: ChartsModel.Tab
    let format: TodayFormat
    let title: LocalizedStringKey
    let tint: Color
    let chartLabel: LocalizedStringKey
    let error: LocalizedStringKey
    let emptyTitle: LocalizedStringKey
    let emptySubtitle: LocalizedStringKey
    let yAxis: DailyDurationChartScale.YAxis
    let yLabel: (Double) -> String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(Theme.Fonts.cardTitle)
                .foregroundStyle(palette.textPrimary)
            HistoryRangePicker(
                selection: Binding(
                    get: { model.range(tab) }, set: { days in Task { await model.selectRange(days, for: tab) } }))
            switch model.history(tab) {
            case .loading: HistoryLoading()
            case .failed: HistoryError(text: error)
            case .empty: HistoryEmpty(title: emptyTitle, subtitle: emptySubtitle)
            case .ready(let days):
                DailyDurationChart(
                    scale: DailyDurationChartScale(days: days, language: format.language, yAxis: yAxis), tint: tint,
                    label: chartLabel, yLabel: yLabel,
                    detail: { format.barDetail($0.label, minutes: $0.totalMinutes) }
                )
            }
        }
        .padding(16)
        .background(palette.surface, in: .rect(cornerRadius: Theme.Radius.card))
    }
}

/// One bar per day on a categorical axis, so empty days keep their slot; a tap shows that day's
/// total under the chart (PWA `barDetail`).
private struct DailyDurationChart: View {
    @Environment(\.palette) private var palette
    let scale: DailyDurationChartScale
    let tint: Color
    let label: LocalizedStringKey
    let yLabel: (Double) -> String
    let detail: (DailyDurationChartScale.Bar) -> String

    @State private var selected: String?

    var body: some View {
        VStack(spacing: 4) {
            Chart(scale.bars) { bar in
                // The PWA leaves 30 % of each day's slot as the gap.
                BarMark(x: .value("Day", bar.date), y: .value("Minutes", bar.totalMinutes), width: .ratio(0.7))
                    .foregroundStyle(tint)
                    .accessibilityLabel(Text(verbatim: detail(bar)))
            }
            .chartXScale(domain: scale.bars.map(\.date))
            .chartYScale(domain: 0...scale.yMax)
            .chartXAxis {
                AxisMarks(values: scale.xTicks.map(\.date)) { value in
                    AxisValueLabel(collisionResolution: .disabled) {
                        if let date = value.as(String.self), let tick = scale.xTicks.first(where: { $0.date == date }) {
                            Text(verbatim: tick.label).axisLabel(palette).fixedSize()
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: scale.yTicks) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(palette.divider)
                    AxisValueLabel {
                        if let minutes = value.as(Double.self) {
                            Text(verbatim: yLabel(minutes)).axisLabel(palette)
                        }
                    }
                }
            }
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    Rectangle().fill(.clear).contentShape(.rect)
                        .onTapGesture { location in
                            guard let plot = proxy.plotFrame else { return }
                            selected = proxy.value(atX: location.x - geometry[plot].origin.x, as: String.self)
                        }
                }
            }
            .frame(height: 200)
            .accessibilityLabel(Text(label))
            .accessibilityIdentifier("historyChart")
            Text(verbatim: selected.flatMap { date in scale.bars.first { $0.date == date } }.map(detail) ?? " ")
                .font(Theme.Fonts.note)
                .foregroundStyle(palette.textSecondary)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("barDetail")
        }
        .onChange(of: scale) { selected = ChartsModel.keptSelection(selected, in: scale.bars.map(\.date)) }
    }
}

private struct HistoryRangePicker: View {
    @Binding var selection: HistoryDays

    var body: some View {
        Picker(selection: $selection) {
            ForEach(HistoryDays.allCases, id: \.self) { days in
                Group {
                    switch days {
                    case .seven: Text("7 days")
                    case .thirty: Text("30 days")
                    case .ninety: Text("90 days")
                    }
                }
                .tag(days)
                .accessibilityIdentifier("range-\(days.rawValue)")
            }
        } label: {
            Text("Range")
        }
        .pickerStyle(.segmented)
    }
}

private struct HistoryLoading: View {
    @Environment(\.palette) private var palette
    var body: some View {
        HStack(spacing: 8) {
            ProgressView().tint(palette.sage)
            Text("Loading…")
        }
        .font(Theme.Fonts.secondary)
        .foregroundStyle(palette.textSecondary)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }
}

private struct HistoryError: View {
    @Environment(\.palette) private var palette
    let text: LocalizedStringKey

    var body: some View {
        Text(text)
            .font(Theme.Fonts.caption)
            .foregroundStyle(palette.danger)
            .accessibilityIdentifier("historyError")
    }
}

private struct HistoryEmpty: View {
    @Environment(\.palette) private var palette
    let title: LocalizedStringKey
    let subtitle: LocalizedStringKey

    var body: some View {
        VStack(spacing: 4) {
            Text(title)
                .font(Theme.Fonts.cardTitle)
                .foregroundStyle(palette.textPrimary)
            Text(subtitle)
                .font(Theme.Fonts.secondary)
                .foregroundStyle(palette.textSecondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("historyEmpty")
    }
}

// MARK: Sleep (SWF-70)

/// The Sleep tab: when the baby sleeps (pattern), the range's averages (KPIs), and night vs naps
/// per day (totals).
private struct SleepTab: View {
    @Environment(\.palette) private var palette
    let model: ChartsModel
    let format: TodayFormat

    var body: some View {
        card("Sleep pattern") {
            Picker(
                selection: Binding(
                    get: { model.patternRange }, set: { days in Task { await model.selectPatternRange(days) } })
            ) {
                ForEach(SleepPatternDays.allCases, id: \.self) { days in
                    Group {
                        switch days {
                        case .seven: Text("7 days")
                        case .fourteen: Text("14 days")
                        case .thirty: Text("30 days")
                        }
                    }
                    .tag(days)
                    .accessibilityIdentifier("patternRange-\(days.rawValue)")
                }
            } label: {
                Text("Range")
            }
            .pickerStyle(.segmented)
            state(.pattern) { SleepPatternChart(stats: $0, format: format) }
        }
        if case .ready(let stats) = model.sleepStats(.pattern), let summary = stats.summary {
            SleepKPIStrip(summary: summary, typical: stats.typical, days: model.patternRange.rawValue, format: format)
        }
        card("Night and naps per day") {
            HistoryRangePicker(
                selection: Binding(
                    get: { model.range(.sleep) }, set: { days in Task { await model.selectRange(days, for: .sleep) } }))
            state(.totals) { SleepTotalsChart(stats: $0, format: format) }
        }
    }

    private func card<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(Theme.Fonts.cardTitle)
                .foregroundStyle(palette.textPrimary)
            content()
        }
        .padding(16)
        .background(palette.surface, in: .rect(cornerRadius: Theme.Radius.card))
    }

    @ViewBuilder
    private func state<Content: View>(
        _ chart: ChartsModel.SleepChart, @ViewBuilder ready: (SleepPatternStats) -> Content
    ) -> some View {
        switch model.sleepStats(chart) {
        case .loading: HistoryLoading()
        case .failed: HistoryError(text: "Could not load the sleep history.")
        case .empty:
            HistoryEmpty(
                title: "No sleep logged yet",
                subtitle: "Completed sleeps in this range will show up here as a daily chart.")
        case .ready(let stats): ready(stats)
        }
    }
}

private struct LegendSwatch: View {
    @Environment(\.palette) private var palette
    let color: Color
    let label: Text
    var line = false

    var body: some View {
        HStack(spacing: 4) {
            if line {
                Capsule().fill(color).frame(width: 14, height: 2)
            } else {
                RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 12, height: 9)
            }
            label
                .font(Theme.Fonts.caption)
                .foregroundStyle(palette.textSecondary)
        }
    }
}

/// Legend items in a row, or stacked when a row doesn't fit (Swedish, large text).
private struct Legend<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { content() }
            VStack(alignment: .leading, spacing: 4) { content() }
        }
    }
}

/// One row per day, today at the bottom; every completed sleep at its time of day. A tap shows
/// that day's split under the chart; a second tap on it, or a tap outside the rows, clears it.
private struct SleepPatternChart: View {
    @Environment(\.palette) private var palette
    let stats: SleepPatternStats
    let format: TodayFormat

    @State private var selected: String?

    private struct Cell: Identifiable {
        let id: Int
        /// Rows count up from today at the bottom.
        let row: Int
        let block: SleepPatternStats.Block
    }

    var body: some View {
        let days = stats.days
        let cells = days.enumerated().flatMap { i, day in
            day.blocks.enumerated().map { j, block in Cell(id: i * 1000 + j, row: days.count - 1 - i, block: block) }
        }
        let labelledRows = WeightChartScale.thinned(days.count, max: 8).map { days.count - 1 - $0 }
        let selectedRow = days.firstIndex { $0.date == selected }.map { days.count - 1 - $0 }
        VStack(alignment: .leading, spacing: 8) {
            Chart {
                if let selectedRow {
                    RectangleMark(
                        xStart: .value("Start", 0.0), xEnd: .value("End", 24.0),
                        yStart: .value("Row", Double(selectedRow) - 0.5), yEnd: .value("Row", Double(selectedRow) + 0.5)
                    )
                    .foregroundStyle(palette.surfaceNested)
                }
                ForEach(cells) { cell in
                    RectangleMark(
                        xStart: .value("Start", cell.block.startHour), xEnd: .value("End", cell.block.endHour),
                        yStart: .value("Row", Double(cell.row) - 0.36), yEnd: .value("Row", Double(cell.row) + 0.36)
                    )
                    .foregroundStyle(cell.block.isNight ? palette.sleepNight : palette.sleepNap)
                    .clipShape(.rect(cornerRadius: 2))
                }
            }
            .chartXScale(domain: 0...24)
            .chartYScale(domain: -0.5...(Double(days.count) - 0.5))
            .chartXAxis {
                AxisMarks(values: [0, 6, 12, 18, 24]) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(palette.divider)
                    AxisValueLabel {
                        if let hour = value.as(Int.self) {
                            Text(verbatim: String(format: "%02d", hour)).axisLabel(palette)
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: labelledRows) { value in
                    AxisValueLabel {
                        if let row = value.as(Int.self), days.indices.contains(days.count - 1 - row) {
                            Text(verbatim: ChartDate.short(days[days.count - 1 - row].date, language: format.language))
                                .axisLabel(palette).fixedSize()
                        }
                    }
                }
            }
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    Rectangle().fill(.clear).contentShape(.rect)
                        .onTapGesture { location in
                            guard let plot = proxy.plotFrame,
                                let y = proxy.value(atY: location.y - geometry[plot].origin.y, as: Double.self)
                            else { return }
                            let index = days.count - 1 - Int(y.rounded())
                            let date = days.indices.contains(index) ? days[index].date : nil
                            selected = date == selected ? nil : date
                        }
                }
            }
            .frame(height: max(200, CGFloat(days.count) * 12 + 40))
            .accessibilityLabel(Text("Sleep pattern by time of day"))
            .accessibilityIdentifier("sleepPatternChart")
            Legend {
                LegendSwatch(color: palette.sleepNight, label: Text("Night"))
                LegendSwatch(color: palette.sleepNap, label: Text("Naps"))
            }
            Text(verbatim: days.first { $0.date == selected }.map(format.patternDayDetail) ?? " ")
                .font(Theme.Fonts.caption)
                .foregroundStyle(palette.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("patternDetail")
        }
        .onChange(of: stats) { selected = ChartsModel.keptSelection(selected, in: stats.days.map(\.date)) }
    }
}

/// "Last N days": six tiles over the range's completed, logged days.
private struct SleepKPIStrip: View {
    @Environment(\.palette) private var palette
    let summary: SleepPatternStats.Summary
    let typical: SleepPatternStats.TypicalRange
    let days: Int
    let format: TodayFormat

    @Environment(\.dynamicTypeSize) private var typeSize

    private struct Tile {
        let label: LocalizedStringKey
        let value: String
        let detail: Text
    }

    var body: some View {
        let nights = summary.nights
        let tiles = [
            Tile(
                label: "24h average", value: duration(summary.averageTotalMinutes),
                detail: Text(verbatim: format.typicalHours(typical))),
            Tile(
                label: "Night", value: duration(summary.averageNightMinutes),
                detail: Text(
                    verbatim: format.napsShare(minutes: summary.averageNapMinutes, percent: summary.nightSharePercent))),
            Tile(
                label: "Wakings", value: nights.map { format.wakingsPerNight($0.wakingsPerNight) } ?? "—",
                detail: Text("per night")),
            Tile(
                label: "Longest", value: nights.map { duration($0.longestStretchMinutes) } ?? "—",
                detail: Text("overnight stretch")),
            Tile(
                label: "Bedtime", value: nights.map { TodayFormat.clockMinute($0.medianBedtimeMinute) } ?? "—",
                detail: Text("median")),
            Tile(
                label: "Morning", value: nights.map { TodayFormat.clockMinute($0.medianWakeMinute) } ?? "—",
                detail: Text("median wake")),
        ]
        // Three across; two at accessibility sizes, so values wrap instead of truncating.
        let columns = typeSize.isAccessibilitySize ? 2 : 3
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: format.lastDays(days))
                .font(Theme.Fonts.rowTime.weight(.semibold))
                .foregroundStyle(palette.textSecondary)
            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                ForEach(Array(stride(from: 0, to: tiles.count, by: columns)), id: \.self) { start in
                    GridRow {
                        ForEach(start..<min(start + columns, tiles.count), id: \.self) { tile(tiles[$0]) }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sleepKpis")
    }

    private func duration(_ minutes: Int) -> String { format.duration(Double(minutes) * 60) }

    private func tile(_ tile: Tile) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(tile.label)
                .font(Theme.Fonts.caption)
                .foregroundStyle(palette.textSecondary)
            Text(verbatim: tile.value)
                .font(Theme.Fonts.row.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(palette.tint(.sleep))
            tile.detail
                .font(Theme.Fonts.meta)
                .foregroundStyle(palette.textTertiary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(palette.surfaceNested, in: .rect(cornerRadius: Theme.Radius.card))
        .accessibilityElement(children: .combine)
    }
}

/// Night and nap minutes stacked per day, the trailing 7-day average and the age-typical band.
private struct SleepTotalsChart: View {
    @Environment(\.palette) private var palette
    let stats: SleepPatternStats
    let format: TodayFormat

    @State private var selected: String?

    var body: some View {
        let days = stats.days
        let low = Double(stats.typical.low * 60)
        let high = Double(stats.typical.high * 60)
        // The axis must also reach the band's top; only its ticks and labels are used.
        let scale = DailyDurationChartScale(
            days: days.map { DailyDuration(date: $0.date, totalMinutes: max($0.totalMinutes, Int(high))) },
            language: format.language, yAxis: .hours)
        let averages = days.compactMap { day in day.averageMinutes.map { (date: day.date, minutes: $0) } }
        VStack(alignment: .leading, spacing: 8) {
            Chart {
                RectangleMark(yStart: .value("Typical low", low), yEnd: .value("Typical high", high))
                    .foregroundStyle(palette.sage.opacity(0.1))
                ForEach(days) { day in
                    BarMark(
                        x: .value("Day", day.date), yStart: .value("Minutes", 0),
                        yEnd: .value("Minutes", day.nightMinutes), width: .ratio(0.7)
                    )
                    .foregroundStyle(palette.sleepNight)
                    .accessibilityLabel(Text(verbatim: format.patternDayDetail(day)))
                    BarMark(
                        x: .value("Day", day.date), yStart: .value("Minutes", day.nightMinutes),
                        yEnd: .value("Minutes", day.totalMinutes), width: .ratio(0.7)
                    )
                    .foregroundStyle(palette.sleepNap)
                    .accessibilityHidden(true)
                }
                ForEach(averages, id: \.date) { point in
                    LineMark(x: .value("Day", point.date), y: .value("Average", point.minutes))
                        .foregroundStyle(palette.textPrimary.opacity(0.8))
                        .lineStyle(StrokeStyle(lineWidth: 2))
                        .interpolationMethod(.monotone)
                        .accessibilityHidden(true)
                }
            }
            .chartXScale(domain: days.map(\.date))
            .chartYScale(domain: 0...scale.yMax)
            .chartXAxis {
                AxisMarks(values: scale.xTicks.map(\.date)) { value in
                    AxisValueLabel(collisionResolution: .disabled) {
                        if let date = value.as(String.self), let tick = scale.xTicks.first(where: { $0.date == date }) {
                            Text(verbatim: tick.label).axisLabel(palette).fixedSize()
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: scale.yTicks) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(palette.divider)
                    AxisValueLabel {
                        if let minutes = value.as(Double.self) {
                            Text(verbatim: format.hourTick(minutes)).axisLabel(palette)
                        }
                    }
                }
            }
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    Rectangle().fill(.clear).contentShape(.rect)
                        .onTapGesture { location in
                            guard let plot = proxy.plotFrame else { return }
                            selected = proxy.value(atX: location.x - geometry[plot].origin.x, as: String.self)
                        }
                }
            }
            .frame(height: 200)
            .accessibilityLabel(Text("Sleep per day"))
            .accessibilityIdentifier("historyChart")
            Text(verbatim: days.first { $0.date == selected }.map(format.patternDayDetail) ?? " ")
                .font(Theme.Fonts.caption)
                .foregroundStyle(palette.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("barDetail")
            Legend {
                LegendSwatch(color: palette.sleepNight, label: Text("Night"))
                LegendSwatch(color: palette.sleepNap, label: Text("Naps"))
                LegendSwatch(color: palette.textPrimary.opacity(0.8), label: Text("7-day average"), line: true)
                LegendSwatch(
                    color: palette.sage.opacity(0.25), label: Text(verbatim: format.typicalLegend(stats.typical)))
            }
            if let today = days.last.flatMap(format.todaySoFar) {
                Text(verbatim: today)
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(palette.textSecondary)
                    .accessibilityIdentifier("sleepTodaySoFar")
            }
        }
        .onChange(of: stats) { selected = ChartsModel.keptSelection(selected, in: stats.days.map(\.date)) }
    }
}

// MARK: Log weight

/// Grams and a date from birth to today; Save posts it, then the confirmation closes the sheet.
struct LogWeightView: View {
    @Environment(\.palette) private var palette
    let store: TodayStore
    let format: TodayFormat
    let baby: Baby

    @State private var gramsText = ""
    @State private var date = Date()
    @State private var save = SaveModel<Int>()
    @FocusState private var gramsFocused: Bool
    @Environment(\.dismiss) private var dismiss

    private static var appZone: TimeZone { AppTimeZone.current }

    var body: some View {
        Group {
            if let saved = save.saved {
                SavedConfirmationView(
                    title: Text("Weight logged"), subtitle: format.savedWeight(saved), tint: palette.sage,
                    backLabel: "Back to Trends", backToToday: { dismiss() })
            } else {
                form
            }
        }
        .interactiveDismissDisabled(save.pending)
    }

    private var form: some View {
        let grams = WeightRules.grams(gramsText)
        return VStack(spacing: 14) {
            SheetHeader(
                image: Image(systemName: "scalemass"), tint: palette.sage, title: "Log weight",
                subtitle: Text("\(baby.name) · now"))
            TextField(text: $gramsText, prompt: Text("Weight (g)").foregroundStyle(palette.textTertiary)) {
                Text("Weight (g)")
            }
            .keyboardType(.numberPad)
            .focused($gramsFocused)
            .disabled(save.pending)
            .onChange(of: gramsText) { _, text in
                let clean = WeightRules.sanitize(text)
                if clean != text { gramsText = clean }
            }
            .fieldBackground()
            .accessibilityIdentifier("gramsField")
            // The date is a Stockholm calendar day, like everywhere in the app.
            DatePicker("Date", selection: $date, in: pickableDates, displayedComponents: .date)
                .environment(\.timeZone, Self.appZone)
                .tint(palette.sage)
                .disabled(save.pending)
                .accessibilityIdentifier("weightDatePicker")
                .fieldBackground()
            ErrorText(error: save.error)
            Button {
                guard let grams else { return }
                let measuredOn = AppTimeZone.appDateString(at: date)
                Task {
                    await save.save(store) { session, babyId throws(FlowError) in
                        _ = try await session.logWeight(babyId: babyId, measuredOn: measuredOn, grams: grams)
                        return grams
                    }
                }
            } label: {
                PendingLabel(title: "Save", pending: save.pending)
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(grams == nil || save.pending)
            .accessibilityIdentifier("saveButton")
        }
        .onAppear { gramsFocused = true }
    }

    /// Birth date … today, in Stockholm.
    private var pickableDates: ClosedRange<Date> {
        let now = Date()
        let birth = (try? AppTimeZone.dayRange(baby.birthDate).start) ?? now
        return min(birth, now)...now
    }
}

// MARK: Edit weight

/// Edit or delete a logged weight entry (mirrors `frontend/src/routes/charts/weight/[weightId]/+page.svelte`).
struct EditWeightView: View {
    @Environment(\.palette) private var palette
    let format: TodayFormat
    let baby: Baby

    @State private var model: WeightEditModel
    @State private var confirmingDelete = false
    @Environment(\.dismiss) private var dismiss

    private static var appZone: TimeZone { AppTimeZone.current }

    init(session: AppSession, format: TodayFormat, baby: Baby, weight: Weight) {
        self.format = format
        self.baby = baby
        _model = State(initialValue: WeightEditModel(session: session, weight: weight))
    }

    var body: some View {
        VStack(spacing: 14) {
            SheetHeader(
                image: Image(systemName: "scalemass"), tint: palette.sage, title: "Edit weight",
                subtitle: Text(verbatim: baby.name))
            TextField(text: $model.gramsText, prompt: Text("Weight (g)").foregroundStyle(palette.textTertiary)) {
                Text("Weight (g)")
            }
            .keyboardType(.numberPad)
            .disabled(model.pending != nil)
            .onChange(of: model.gramsText) { _, text in
                let clean = WeightRules.sanitize(text)
                if clean != text { model.gramsText = clean }
            }
            .fieldBackground()
            .accessibilityIdentifier("gramsField")
            DatePicker("Date", selection: $model.date, in: pickableDates, displayedComponents: .date)
                .environment(\.timeZone, Self.appZone)
                .tint(palette.sage)
                .disabled(model.pending != nil)
                .accessibilityIdentifier("weightDatePicker")
                .fieldBackground()
            TextField(text: $model.notes, prompt: Text("Note").foregroundStyle(palette.textTertiary)) {
                Text("Note")
            }
            .disabled(model.pending != nil)
            .fieldBackground()
            .accessibilityIdentifier("weightNoteField")
            ErrorText(error: model.error)
            Button {
                Task { await model.save() }
            } label: {
                PendingLabel(title: "Save", pending: model.pending == .save)
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(!model.canSave)
            .accessibilityIdentifier("saveWeightButton")
            Button(role: .destructive) {
                confirmingDelete = true
            } label: {
                PendingLabel(title: "Delete weight", pending: model.pending == .delete, tint: palette.danger)
            }
            .buttonStyle(TextActionStyle(tint: palette.danger))
            .disabled(model.pending != nil)
            .accessibilityIdentifier("deleteWeightButton")
        }
        .interactiveDismissDisabled(model.pending != nil)
        .onChange(of: model.finished) { _, finished in
            if finished { dismiss() }
        }
        .alert("Delete this weight? This cannot be undone.", isPresented: $confirmingDelete) {
            Button("Delete weight", role: .destructive) { Task { await model.delete() } }
                .accessibilityIdentifier("confirmDeleteWeightButton")
            Button("Cancel", role: .cancel) {}
        }
    }

    private var pickableDates: ClosedRange<Date> {
        let now = Date()
        let birth = (try? AppTimeZone.dayRange(baby.birthDate).start) ?? now
        return min(birth, now)...now
    }
}
