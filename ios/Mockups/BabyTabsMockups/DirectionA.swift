import Charts
import SwiftUI

// Direction A′ · "System, compact": the Apple Health / Settings idiom made dense. A Liquid Glass
// tab bar replaces Today's header buttons, content sits in compact inset grouped lists under an
// inline title, and logging opens from a `+` menu into sheets with detents. System semantic
// colors, sage as the app tint.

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

    /// Dense: an inline title, one-line rows and compact sections, so the status, the summary,
    /// the development note and the timeline all fit above the tab bar.
    private var todayList: some View {
        List {
            Section {
                row(.sleep, "Sleep", "Awake \(Sample.awakeFor)", "since \(Sample.awakeSince)")
                row(.bottle, "Feed", Sample.lastFeed, "\(Sample.lastFeedAgo) · next R")
                row(.diaper, "Diaper", Sample.lastDiaper, Sample.lastDiaperAgo)
                row(.vitaminD, "Vitamin D", "✓ \(Sample.vitaminDBy)", Sample.vitaminDAt)
            }

            Section {
                HStack(spacing: 0) {
                    total(.sleep, Sample.sleepTotal, Sample.sleepCount)
                    total(.bottle, Sample.feedTotal, Sample.feedCount)
                    total(.diaper, Sample.diaperTotal, Sample.diaperBreakdown)
                }
                .compactRow()
                NavigationLink {
                } label: {
                    Label {
                        Text(
                            "\(Sample.weekNote) · \(Sample.weekNoteName) \(Text(verbatim: "· Leap 3 in 5 d").foregroundStyle(.secondary))"
                        )
                    } icon: {
                        Image(systemName: "sparkles").foregroundStyle(Color.sage)
                    }
                    .font(.subheadline)
                }
                .compactRow()
            }

            Section {
                ForEach(Sample.timeline) { event in
                    HStack(spacing: 10) {
                        Text(event.time).monospacedDigit().foregroundStyle(.secondary).frame(
                            width: 46, alignment: .leading)
                        icon(event.kind, size: 22)
                        Text(event.text).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(event.by).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    .font(.subheadline)
                    .compactRow()
                }
            } header: {
                HStack {
                    Text(Sample.dayLabel).textCase(nil)
                    Spacer()
                    Image(systemName: "chevron.left")
                    Image(systemName: "chevron.right").foregroundStyle(.quaternary).padding(.leading, 14)
                }
                .font(.subheadline.weight(.semibold))
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .environment(\.defaultMinListRowHeight, 30)
        .contentMargins(.top, 4, for: .scrollContent)
        .navigationTitle("\(Sample.babyName) · \(Sample.babyAge)")
        .navigationBarTitleDisplayMode(.inline)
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
                .buttonStyle(.glassProminent)
                .accessibilityLabel("Log")
            }
        }
    }

    /// One line per tracked kind: label left, state and when right.
    private func row(_ kind: Sample.Kind, _ title: String, _ value: String, _ detail: String) -> some View {
        LabeledContent {
            HStack(spacing: 6) {
                Text(value).foregroundStyle(.primary)
                Text(detail).foregroundStyle(.secondary)
            }
            .lineLimit(1)
        } label: {
            Label {
                Text(title)
            } icon: {
                icon(kind, size: 22)
            }
        }
        .font(.subheadline)
        .compactRow()
    }

    private func total(_ kind: Sample.Kind, _ value: String, _ label: String) -> some View {
        VStack(spacing: 1) {
            Text(value).font(.subheadline.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
            Text(label).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }
}

extension View {
    /// Tighter than the system's row padding, so ≥ 6 timeline rows clear the tab bar.
    fileprivate func compactRow() -> some View {
        listRowInsets(EdgeInsets(top: 7, leading: 16, bottom: 7, trailing: 16))
    }
}

/// Settings-style rounded-square icon badges.
private func icon(_ kind: Sample.Kind, size: CGFloat = 28) -> some View {
    let color: Color =
        switch kind {
        case .sleep: .sage
        case .breastfeed, .bottle: .peach
        case .diaper: .gray
        case .vitaminD: .purple
        }
    return Image(systemName: kind.symbol)
        .font(.system(size: size / 2, weight: .semibold))
        .foregroundStyle(.white)
        .frame(width: size, height: size)
        .background(color.gradient, in: .rect(cornerRadius: size / 4))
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
                    Button {
                    } label: {
                        Label("Pause", systemImage: "pause.fill").frame(maxWidth: .infinity, minHeight: 34)
                    }
                    .buttonStyle(.glass)
                    Button {
                    } label: {
                        Label("Switch to \(Sample.feedOtherSide)", systemImage: "arrow.left.arrow.right").frame(
                            maxWidth: .infinity, minHeight: 34)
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
