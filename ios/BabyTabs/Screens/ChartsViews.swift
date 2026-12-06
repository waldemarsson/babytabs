import Charts
import SwiftUI

// The Charts screen (PWA `routes/charts/{weight,breastfeeding,sleep}`, `ChartsTabs.svelte`,
// `WeightChart.svelte`, `DailyDurationChart.svelte`) and Log weight (`routes/charts/weight/new`).
// Swift Charts draws; the domains, ticks and labels always come from the scale types, never from
// Swift Charts' automatic ones, so the chart matches the PWA's for the same data.

struct ChartsView: View {
    let format: TodayFormat
    let baby: Baby
    let addWeight: () -> Void

    @State private var model: ChartsModel

    init(store: TodayStore, format: TodayFormat, baby: Baby, addWeight: @escaping () -> Void) {
        self.format = format
        self.baby = baby
        self.addWeight = addWeight
        _model = State(initialValue: ChartsModel(session: store.session, babyId: baby.id))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ScreenHeader(title: "Charts")
                ChartsTabs(selection: $model.tab)
                switch model.tab {
                case .weight: weightTab
                case .breastfeeding:
                    HistoryCard(
                        model: model, tab: .breastfeeding, format: format, title: "Breastfeeding (Charts)",
                        chartLabel: "Breastfeeding minutes per day", error: "Could not load the breastfeeding history.",
                        emptyTitle: "No breastfeeding sessions yet",
                        emptySubtitle: "Completed sessions in this range will show up here as a daily chart.",
                        yAxis: .minutes, yLabel: format.minutesTick
                    )
                case .sleep:
                    HistoryCard(
                        model: model, tab: .sleep, format: format, title: "Sleep",
                        chartLabel: "Sleep per day", error: "Could not load the sleep history.",
                        emptyTitle: "No sleep logged yet",
                        emptySubtitle: "Completed sleeps in this range will show up here as a daily chart.",
                        yAxis: .hours, yLabel: format.hourTick
                    )
                }
            }
            .padding(.horizontal, Theme.Spacing.screenHorizontal)
            .padding(.top, 24)
            .padding(.bottom, 40)
        }
        .background(Theme.Colors.bg)
        // Again on every return, so a weight logged from here shows at once.
        .onAppear { Task { await model.loadWeights() } }
        .task(id: model.tab) { await model.loadHistory(model.tab) }
    }

    // MARK: Weight

    @ViewBuilder
    private var weightTab: some View {
        switch model.weights {
        case .loading:
            ProgressView().tint(Theme.Colors.sage).frame(maxWidth: .infinity).padding(.vertical, 24)
        case .failed(let error):
            ErrorText(error: error)
        case .loaded(let weights) where weights.isEmpty:
            VStack(spacing: 4) {
                Image(systemName: "chart.line.uptrend.xyaxis")
                    .font(.system(size: 30))
                    .foregroundStyle(Theme.Colors.sage.opacity(0.5))
                    .padding(.bottom, 4)
                Text("No weights yet")
                    .font(Theme.Fonts.cardTitle)
                    .foregroundStyle(Theme.Colors.textPrimary)
                Text("Log your baby's weight to start tracking growth over time.")
                    .font(Theme.Fonts.secondary)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(22)
            .background(Theme.Colors.surface, in: .rect(cornerRadius: Theme.Radius.card))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("weightEmptyCard")
        case .loaded(let weights):
            WeightChart(scale: WeightChartScale(weights: weights, language: format.language))
                .padding(16)
                .background(Theme.Colors.surface, in: .rect(cornerRadius: Theme.Radius.card))
        }
        Button("+ Add weight", action: addWeight)
            .buttonStyle(PrimaryButtonStyle())
            .accessibilityIdentifier("addWeightButton")
        if case .loaded(let weights) = model.weights, !weights.isEmpty {
            VStack(spacing: 10) {
                ForEach(WeightRow.build(weights)) { row in
                    weightRow(row)
                }
            }
        }
    }

    private func weightRow(_ row: WeightRow) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: ChartDate.long(row.weight.measuredOn, language: format.language))
                    .font(Theme.Fonts.row.weight(.semibold))
                    .foregroundStyle(Theme.Colors.textPrimary)
                if let age = format.babyAge(birthDate: baby.birthDate, on: row.weight.measuredOn) {
                    Text(verbatim: age)
                        .font(Theme.Fonts.rowTime)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
            }
            Spacer(minLength: 0)
            Text(verbatim: format.grams(row.weight.grams))
                .font(Theme.Fonts.secondary)
                .foregroundStyle(Theme.Colors.textSecondary)
            if let delta = row.deltaGrams {
                // Peach, not danger: a lighter reading is worth noticing but isn't an error.
                Text(verbatim: format.weightDelta(delta))
                    .font(Theme.Fonts.secondary.weight(.bold))
                    .foregroundStyle(delta < 0 ? Theme.Colors.peach : Theme.Colors.sage)
                    .frame(minWidth: 64, alignment: .trailing)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(Theme.Colors.surface, in: .rect(cornerRadius: Theme.Radius.card))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("weightRow")
    }
}

/// Three equal pills, the selected one sage (PWA `ChartsTabs.svelte`).
private struct ChartsTabs: View {
    @Binding var selection: ChartsModel.Tab

    var body: some View {
        HStack(spacing: 4) {
            tab(.weight, "Weight", id: "weight")
            tab(.breastfeeding, "Breastfeeding (Charts)", id: "breastfeeding")
            tab(.sleep, "Sleep", id: "sleep")
        }
        .padding(4)
        .background(Theme.Colors.surface, in: .capsule)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Chart type"))
    }

    private func tab(_ tab: ChartsModel.Tab, _ title: LocalizedStringKey, id: String) -> some View {
        let selected = selection == tab
        return Button { selection = tab } label: {
            Text(title)
                .font(Theme.Fonts.caption.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(selected ? Theme.Colors.sageTextOn : Theme.Colors.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(selected ? Theme.Colors.sage : .clear, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("chartsTab-\(id)")
    }
}

/// The y-axis and x-axis labels' look (PWA `.y-label`/`.x-label`, 9.5 px tertiary).
private extension View {
    func axisLabel() -> some View {
        font(.system(size: 10)).foregroundStyle(Theme.Colors.textTertiary)
    }
}

private struct WeightChart: View {
    let scale: WeightChartScale

    var body: some View {
        Chart {
            ForEach(scale.points) { point in
                // A single reading has nothing to connect: a lone dot.
                if scale.points.count > 1 {
                    LineMark(x: .value("Date", point.date), y: .value("Grams", point.grams))
                        .foregroundStyle(Theme.Colors.sage)
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                }
                PointMark(x: .value("Date", point.date), y: .value("Grams", point.grams))
                    .foregroundStyle(Theme.Colors.sage)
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
                AxisValueLabel { Text(verbatim: " ").axisLabel() }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geometry in
                if let plotFrame = proxy.plotFrame {
                    let plot = geometry[plotFrame]
                    ForEach(scale.xTicks, id: \.date) { tick in
                        if let x = proxy.position(forX: tick.date) {
                            Text(verbatim: tick.label).axisLabel().fixedSize()
                                .position(x: plot.minX + x, y: plot.maxY + 12)
                        }
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: scale.yTicks) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(Theme.Colors.divider)
                AxisValueLabel {
                    if let grams = value.as(Double.self) {
                        Text(verbatim: TodayFormat.groupedGrams(Int(grams))).axisLabel()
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
    let model: ChartsModel
    let tab: ChartsModel.Tab
    let format: TodayFormat
    let title: LocalizedStringKey
    let chartLabel: LocalizedStringKey
    let error: LocalizedStringKey
    let emptyTitle: LocalizedStringKey
    let emptySubtitle: LocalizedStringKey
    let yAxis: DailyDurationChartScale.YAxis
    let yLabel: (Double) -> String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text(title)
                    .font(Theme.Fonts.body.weight(.bold))
                    .foregroundStyle(Theme.Colors.textPrimary)
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    ForEach(HistoryDays.allCases, id: \.self) { days in
                        rangeOption(days)
                    }
                }
            }
            switch model.history(tab) {
            case .loading:
                HStack(spacing: 8) {
                    ProgressView().tint(Theme.Colors.sage)
                    Text("Loading…")
                }
                .font(Theme.Fonts.secondary)
                .foregroundStyle(Theme.Colors.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
            case .failed:
                Text(error)
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.danger)
                    .accessibilityIdentifier("historyError")
            case .empty:
                VStack(spacing: 4) {
                    Text(emptyTitle)
                        .font(Theme.Fonts.cardTitle)
                        .foregroundStyle(Theme.Colors.textPrimary)
                    Text(emptySubtitle)
                        .font(Theme.Fonts.secondary)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 22)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("historyEmpty")
            case .ready(let days):
                DailyDurationChart(
                    scale: DailyDurationChartScale(days: days, language: format.language, yAxis: yAxis),
                    label: chartLabel, yLabel: yLabel,
                    detail: { format.barDetail($0.label, minutes: $0.totalMinutes) }
                )
            }
        }
        .padding(16)
        .background(Theme.Colors.surface, in: .rect(cornerRadius: Theme.Radius.card))
    }

    private func rangeOption(_ days: HistoryDays) -> some View {
        let selected = model.range(tab) == days
        return Button { Task { await model.selectRange(days, for: tab) } } label: {
            Group {
                switch days {
                case .seven: Text("7 days")
                case .thirty: Text("30 days")
                case .ninety: Text("90 days")
                }
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(selected ? Theme.Colors.sageTextOn : Theme.Colors.textSecondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(selected ? Theme.Colors.sage : .clear, in: .capsule)
            .overlay(Capsule().strokeBorder(selected ? Theme.Colors.sage : Theme.Colors.surfaceAlt, lineWidth: 1))
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("range-\(days.rawValue)")
    }
}

/// One bar per day on a categorical axis, so empty days keep their slot; a tap shows that day's
/// total under the chart (PWA `barDetail`).
private struct DailyDurationChart: View {
    let scale: DailyDurationChartScale
    let label: LocalizedStringKey
    let yLabel: (Double) -> String
    let detail: (DailyDurationChartScale.Bar) -> String

    @State private var selected: String?

    var body: some View {
        VStack(spacing: 4) {
            Chart(scale.bars) { bar in
                // The PWA leaves 30 % of each day's slot as the gap.
                BarMark(x: .value("Day", bar.date), y: .value("Minutes", bar.totalMinutes), width: .ratio(0.7))
                    .foregroundStyle(Theme.Colors.sage)
                    .accessibilityLabel(Text(verbatim: detail(bar)))
            }
            .chartXScale(domain: scale.bars.map(\.date))
            .chartYScale(domain: 0...scale.yMax)
            .chartXAxis {
                AxisMarks(values: scale.xTicks.map(\.date)) { value in
                    AxisValueLabel(collisionResolution: .disabled) {
                        if let date = value.as(String.self), let tick = scale.xTicks.first(where: { $0.date == date }) {
                            Text(verbatim: tick.label).axisLabel().fixedSize()
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: scale.yTicks) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(Theme.Colors.divider)
                    AxisValueLabel {
                        if let minutes = value.as(Double.self) {
                            Text(verbatim: yLabel(minutes)).axisLabel()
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
                .font(.system(size: 12))
                .foregroundStyle(Theme.Colors.textSecondary)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("barDetail")
        }
        .onChange(of: scale) { selected = nil }
    }
}

// MARK: Log weight

/// Grams and a date from birth to today; Save posts it, then the confirmation returns to Charts.
struct LogWeightView: View {
    let store: TodayStore
    let format: TodayFormat
    let baby: Baby
    let backToCharts: () -> Void

    @State private var gramsText = ""
    @State private var date = Date()
    @State private var save = SaveModel<Int>()
    @FocusState private var gramsFocused: Bool

    private static let stockholm = TimeZone(identifier: AppTimeZone.id)!

    var body: some View {
        if let saved = save.saved {
            SavedConfirmationView(title: "Weight logged", subtitle: format.savedWeight(saved), tint: Theme.Colors.sage, backLabel: "Back to Charts", backToToday: backToCharts)
                .frame(maxHeight: .infinity)
                .screenLayout()
        } else {
            form
        }
    }

    private var form: some View {
        let grams = WeightRules.grams(gramsText)
        return VStack(spacing: 16) {
            ScreenHeader(title: "Log weight", subtitle: Text("\(baby.name) · now"))
            FormField(label: "Weight (g)") {
                TextField(text: $gramsText) { Text(verbatim: "") }
                    .keyboardType(.numberPad)
                    .focused($gramsFocused)
                    .disabled(save.pending)
                    .onChange(of: gramsText) { _, text in
                        let clean = WeightRules.sanitize(text)
                        if clean != text { gramsText = clean }
                    }
                    .accessibilityIdentifier("gramsField")
            }
            FormField(label: "Date") {
                DatePicker("Date", selection: $date, in: pickableDates, displayedComponents: .date)
                    .labelsHidden()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // The date is a Stockholm calendar day, like everywhere in the app.
                    .environment(\.timeZone, Self.stockholm)
                    .disabled(save.pending)
                    .accessibilityIdentifier("weightDatePicker")
            }
            ErrorText(error: save.error)
            Spacer()
            Button {
                guard let grams else { return }
                let measuredOn = AppTimeZone.appDateString(at: date)
                Task {
                    await save.save(store) { session, babyId throws(FlowError) in
                        _ = try await session.logWeight(babyId: babyId, measuredOn: measuredOn, grams: grams)
                        return grams
                    }
                }
            } label: { PendingLabel(title: "Save", pending: save.pending) }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(grams == nil || save.pending)
                .accessibilityIdentifier("saveButton")
        }
        .screenLayout()
        .onAppear { gramsFocused = true }
    }

    /// Birth date … today, in Stockholm.
    private var pickableDates: ClosedRange<Date> {
        let now = Date()
        let birth = (try? AppTimeZone.dayRange(baby.birthDate).start) ?? now
        return min(birth, now)...now
    }
}
