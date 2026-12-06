import Charts
import SwiftUI

// Direction A · "System": the Apple Health / Settings idiom. A Liquid Glass tab bar replaces
// Today's header buttons, content sits in inset grouped lists under large titles, and logging
// opens in sheets with detents. System semantic colors, sage as the app tint.

enum SystemTab: Hashable { case today, charts, development, settings }

struct SystemToday: View {
    @State var tab: SystemTab = .today
    @State var feedSheet = false

    init(tab: SystemTab = .today, feedSheet: Bool = false) {
        _tab = State(initialValue: tab)
        _feedSheet = State(initialValue: feedSheet)
    }

    var body: some View {
        TabView(selection: $tab) {
            Tab("Today", systemImage: "sun.horizon.fill", value: SystemTab.today) {
                NavigationStack { todayList }
            }
            Tab("Charts", systemImage: "chart.bar.xaxis", value: SystemTab.charts) {
                NavigationStack { SystemCharts() }
            }
            Tab("Development", systemImage: "sparkles", value: SystemTab.development) {
                NavigationStack { Text(verbatim: "").navigationTitle("Development") }
            }
            Tab("Settings", systemImage: "gearshape.fill", value: SystemTab.settings) {
                NavigationStack { Text(verbatim: "").navigationTitle("Settings") }
            }
        }
        .tint(.sage)
        .sheet(isPresented: $feedSheet) {
            SystemBreastfeed()
                .presentationDetents([.medium, .large], selection: .constant(.large))
                .presentationDragIndicator(.visible)
        }
    }

    private var todayList: some View {
        List {
            Section {
                row("Sleep", Sample.Kind.sleep, value: "Awake \(Sample.awakeFor)", detail: "since \(Sample.awakeSince)")
                row("Last feed", Sample.Kind.bottle, value: Sample.lastFeed, detail: Sample.lastFeedAgo)
                row("Next breast", Sample.Kind.breastfeed, value: Sample.nextBreast, detail: "suggested")
                row("Diaper", Sample.Kind.diaper, value: Sample.lastDiaper, detail: Sample.lastDiaperAgo)
                row("Vitamin D", Sample.Kind.vitaminD, value: "Given by \(Sample.vitaminDBy)", detail: Sample.vitaminDAt)
            } header: {
                Text("Now")
            }

            Section {
                HStack(spacing: 10) {
                    quickLog("Sleep", "moon.zzz.fill")
                    quickLog("Feed", "waterbottle.fill")
                    quickLog("Diaper", "humidity.fill")
                    quickLog("Vit. D", "sun.max.fill")
                }
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                .listRowBackground(Color.clear)
            }

            Section {
                NavigationLink {
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(Sample.weekNote) · \(Sample.weekNoteName)").font(.body)
                        Text(Sample.leap).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Development")
            }

            Section {
                summary("Sleep", Sample.sleepCount, Sample.sleepTotal, .sleep)
                summary("Feed", Sample.feedCount, Sample.feedTotal, .bottle)
                summary("Diapers", Sample.diaperBreakdown, Sample.diaperTotal, .diaper)
            } header: {
                Text("Summary")
            }

            Section {
                ForEach(Sample.timeline) { event in
                    HStack(spacing: 12) {
                        icon(event.kind)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(event.text)
                            Text(event.end.map { "\(event.time)–\($0)" } ?? event.time)
                                .font(.footnote).monospacedDigit().foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(event.by).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                    }
                }
            } header: {
                HStack {
                    Image(systemName: "chevron.left")
                    Spacer()
                    Text(Sample.dayLabel).textCase(nil)
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(.quaternary)
                }
                .font(.subheadline.weight(.semibold))
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(Sample.babyName)
        .navigationSubtitle("\(Sample.babyAge) · \(Sample.greeting)")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Menu {
                    Button("Elsa", systemImage: "checkmark") {}
                } label: {
                    Image(systemName: "person.2.fill")
                }
                .accessibilityLabel("Choose baby")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Sleep", systemImage: "moon.zzz") {}
                    Button("Breastfeed", systemImage: "circle.circle") {}
                    Button("Bottle", systemImage: "waterbottle") {}
                    Button("Diaper", systemImage: "humidity") {}
                    Button("Vitamin D", systemImage: "sun.max") {}
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Log")
            }
        }
    }

    private func row(_ title: String, _ kind: Sample.Kind, value: String, detail: String) -> some View {
        LabeledContent {
            VStack(alignment: .trailing, spacing: 1) {
                Text(value).foregroundStyle(.primary)
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
        } label: {
            Label { Text(title) } icon: { icon(kind) }
        }
    }

    private func summary(_ title: String, _ breakdown: String, _ total: String, _ kind: Sample.Kind) -> some View {
        LabeledContent {
            Text(total).monospacedDigit()
        } label: {
            Label {
                HStack(spacing: 8) {
                    Text(title)
                    Text(breakdown).font(.footnote).foregroundStyle(.secondary)
                }
            } icon: { icon(kind) }
        }
    }

    private func quickLog(_ title: String, _ symbol: String) -> some View {
        Button {} label: {
            VStack(spacing: 6) {
                Image(systemName: symbol).font(.title3)
                Text(title).font(.caption.weight(.semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 58)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.roundedRectangle(radius: 14))
    }
}

/// Settings-style rounded-square icon badges.
private func icon(_ kind: Sample.Kind) -> some View {
    let color: Color = switch kind {
    case .sleep: .sage
    case .breastfeed, .bottle: .peach
    case .diaper: .gray
    case .vitaminD: .purple
    }
    return Image(systemName: kind.symbol)
        .font(.system(size: 14, weight: .semibold))
        .foregroundStyle(.white)
        .frame(width: 28, height: 28)
        .background(color.gradient, in: .rect(cornerRadius: 7))
}

/// The running breastfeed as a large-detent sheet over Today.
private struct SystemBreastfeed: View {
    @State private var side = "Left"

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 6) {
                        Text("Current side · \(Sample.feedSide)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(Sample.feedTimer)
                            .font(.system(size: 64, weight: .semibold))
                            .monospacedDigit()
                        Text("Started \(Sample.feedStarted) · \(Sample.feedTotalRunning) total")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    Picker("Side", selection: $side) {
                        Text("Left").tag("Left")
                        Text("Right").tag("Right")
                    }
                    .pickerStyle(.segmented)
                }

                Section("This session") {
                    ForEach(Sample.segments, id: \.side) { segment in
                        LabeledContent(segment.side, value: segment.minutes)
                    }
                    LabeledContent("Total", value: Sample.feedTotalRunning).fontWeight(.semibold)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Breastfeeding")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close", systemImage: "xmark") {}
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Finish", systemImage: "checkmark") {}.buttonStyle(.glassProminent)
                }
            }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 12) {
                    Button {} label: {
                        Label("Pause", systemImage: "pause.fill").frame(maxWidth: .infinity, minHeight: 34)
                    }
                    .buttonStyle(.glass)
                    Button {} label: {
                        Label("Switch to \(Sample.feedOtherSide)", systemImage: "arrow.left.arrow.right").frame(maxWidth: .infinity, minHeight: 34)
                    }
                    .buttonStyle(.glassProminent)
                }
                .controlSize(.large)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            }
        }
        .tint(.sage)
    }
}

/// Health's chart idiom: type and range as segmented controls, the average as the headline.
private struct SystemCharts: View {
    @State private var type: ChartType = .sleep
    @State private var range: ChartRange = .seven

    var body: some View {
        List {
            Section {
                Picker("Chart", selection: $type) {
                    ForEach(ChartType.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
            Section {
                Picker("Range", selection: $range) {
                    ForEach(ChartRange.allCases) { Text($0.short).tag($0) }
                }
                .pickerStyle(.segmented)
                VStack(alignment: .leading, spacing: 2) {
                    Text("DAILY AVERAGE").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(verbatim: "14").font(.largeTitle.weight(.semibold))
                        Text("hr").font(.headline).foregroundStyle(.secondary)
                        Text(verbatim: "11").font(.largeTitle.weight(.semibold))
                        Text("min").font(.headline).foregroundStyle(.secondary)
                    }
                    Text(Sample.sleepRange).font(.subheadline).foregroundStyle(.secondary)
                }
                SleepBars(tint: .sage)
                    .frame(height: 220)
                    .padding(.vertical, 6)
            }
            Section("Days") {
                ForEach(Sample.sleepDays.reversed()) { day in
                    LabeledContent("\(day.label), \(day.date)", value: hoursText(day.hours))
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(12)
        .navigationTitle("Charts")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Add weight", systemImage: "plus") {}
            }
        }
    }
}

func hoursText(_ hours: Double) -> String {
    let minutes = Int((hours * 60).rounded())
    return "\(minutes / 60)h \(minutes % 60)m"
}

/// The 7-day sleep bars, shared by every direction; today's partial day is dimmed.
struct SleepBars: View {
    let tint: Color
    var average: Bool = false

    var body: some View {
        Chart(Sample.sleepDays) { day in
            BarMark(x: .value("Day", day.label), y: .value("Hours", day.hours), width: .ratio(0.6))
                .foregroundStyle(day.date == "Dec 6" ? tint.opacity(0.4) : tint)
                .clipShape(.rect(cornerRadius: 5))
            if average {
                RuleMark(y: .value("Average", 14.18))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
        }
        .chartYScale(domain: 0...16)
        .chartYAxis {
            AxisMarks(position: .trailing, values: [0, 4, 8, 12, 16]) { value in
                AxisGridLine().foregroundStyle(.white.opacity(0.12))
                AxisValueLabel { if let h = value.as(Int.self) { Text(verbatim: "\(h)h") } }
            }
        }
    }
}
