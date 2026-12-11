import BabyTabsCore
import Charts
import SwiftUI

// The Charts screen (PWA `routes/charts/{weight,breastfeeding,sleep}`, `ChartsTabs.svelte`,
// `WeightChart.svelte`, `DailyDurationChart.svelte`) and Log weight (`routes/charts/weight/new`).
// Swift Charts draws; the domains, ticks and labels always come from the scale types, never from
// Swift Charts' automatic ones, so the chart matches the PWA's for the same data.

struct ChartsView: View {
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
        _model = State(initialValue: ChartsModel(session: store.session, babyId: baby.id, birthDate: baby.birthDate))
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
                        tint: EventKind.breastfeed.tint,
                        chartLabel: "Breastfeeding minutes per day", error: "Could not load the breastfeeding history.",
                        emptyTitle: "No breastfeeding sessions yet",
                        emptySubtitle: "Completed sessions in this range will show up here as a daily chart.",
                        yAxis: .minutes, yLabel: format.minutesTick
                    )
                case .sleep:
                    HistoryCard(
                        model: model, tab: .sleep, format: format, title: "Sleep", tint: EventKind.sleep.tint,
                        chartLabel: "Sleep per day", error: "Could not load the sleep history.",
                        emptyTitle: "No sleep logged yet",
                        emptySubtitle: "Completed sleeps in this range will show up here as a daily chart.",
                        yAxis: .hours, yLabel: format.hourTick
                    )
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 40)
        }
        .background(Theme.Colors.bg)
        .navigationTitle(Text("Charts"))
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
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("logWeightSheet")
        }
        .sheet(item: $editingWeight, onDismiss: { Task { await model.loadWeights() } }) { weight in
            EditWeightView(session: store.session, format: format, baby: baby, weight: weight)
                .fittedSheet()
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
    fileprivate func axisLabel() -> some View {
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
                .font(.headline)
                .foregroundStyle(Theme.Colors.textPrimary)
            Picker(
                selection: Binding(
                    get: { model.range(tab) }, set: { days in Task { await model.selectRange(days, for: tab) } })
            ) {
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
                    scale: DailyDurationChartScale(days: days, language: format.language, yAxis: yAxis), tint: tint,
                    label: chartLabel, yLabel: yLabel,
                    detail: { format.barDetail($0.label, minutes: $0.totalMinutes) }
                )
            }
        }
        .padding(16)
        .background(Theme.Colors.surface, in: .rect(cornerRadius: Theme.Radius.card))
    }
}

/// One bar per day on a categorical axis, so empty days keep their slot; a tap shows that day's
/// total under the chart (PWA `barDetail`).
private struct DailyDurationChart: View {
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

/// Grams and a date from birth to today; Save posts it, then the confirmation closes the sheet.
struct LogWeightView: View {
    let store: TodayStore
    let format: TodayFormat
    let baby: Baby

    @State private var gramsText = ""
    @State private var date = Date()
    @State private var save = SaveModel<Int>()
    @FocusState private var gramsFocused: Bool
    @Environment(\.dismiss) private var dismiss

    private static let stockholm = TimeZone(identifier: AppTimeZone.id)!

    var body: some View {
        Group {
            if let saved = save.saved {
                SavedConfirmationView(
                    title: Text("Weight logged"), subtitle: format.savedWeight(saved), tint: Theme.Colors.sage,
                    backLabel: "Back to Charts", backToToday: { dismiss() })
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
                image: Image(systemName: "scalemass"), tint: Theme.Colors.sage, title: "Log weight",
                subtitle: Text("\(baby.name) · now"))
            TextField(text: $gramsText, prompt: Text("Weight (g)").foregroundStyle(Theme.Colors.textTertiary)) {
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
                .environment(\.timeZone, Self.stockholm)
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
    let format: TodayFormat
    let baby: Baby

    @State private var model: WeightEditModel
    @State private var confirmingDelete = false
    @Environment(\.dismiss) private var dismiss

    private static let stockholm = TimeZone(identifier: AppTimeZone.id)!

    init(session: AppSession, format: TodayFormat, baby: Baby, weight: Weight) {
        self.format = format
        self.baby = baby
        _model = State(initialValue: WeightEditModel(session: session, weight: weight))
    }

    var body: some View {
        VStack(spacing: 14) {
            SheetHeader(
                image: Image(systemName: "scalemass"), tint: Theme.Colors.sage, title: "Edit weight",
                subtitle: Text(verbatim: baby.name))
            TextField(text: $model.gramsText, prompt: Text("Weight (g)").foregroundStyle(Theme.Colors.textTertiary)) {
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
                .environment(\.timeZone, Self.stockholm)
                .disabled(model.pending != nil)
                .accessibilityIdentifier("weightDatePicker")
                .fieldBackground()
            TextField(text: $model.notes, prompt: Text("Note").foregroundStyle(Theme.Colors.textTertiary)) {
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
                PendingLabel(title: "Delete weight", pending: model.pending == .delete, tint: Theme.Colors.danger)
            }
            .buttonStyle(TextActionStyle(tint: Theme.Colors.danger))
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
