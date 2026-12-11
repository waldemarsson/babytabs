import SwiftUI

// Direction C′ · "Timeline-first": the day's timeline is the screen, under a two-line status strip
// (status of the four kinds, then the day's totals). Day / Trends switch in the navigation bar,
// logging from a compact bottom toolbar, a running feed in a sheet opened from its live row. Bold
// system colors per category; the current sage/peach palette is dropped (spec D5).

enum JournalMode: Hashable { case day, trends }

extension Sample.Kind {
    fileprivate var color: Color {
        switch self {
        case .sleep: .indigo
        case .breastfeed: .orange
        case .bottle: .yellow
        case .diaper: .teal
        case .vitaminD: .pink
        }
    }
}

struct JournalHome: View {
    @State var mode: JournalMode = .day
    @State var feedSheet = false
    var feedRunning = false

    init(mode: JournalMode = .day, feedRunning: Bool = false) {
        _mode = State(initialValue: mode)
        _feedSheet = State(initialValue: feedRunning)
        self.feedRunning = feedRunning
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                switch mode {
                case .day: day
                case .trends: JournalTrends()
                }
            }
            .background(.black)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button("Elsa", systemImage: "checkmark") {}
                    } label: {
                        HStack(spacing: 4) {
                            Text(Sample.babyName).font(.headline)
                            Image(systemName: "chevron.down").font(.caption.weight(.bold))
                        }
                    }
                    .accessibilityLabel("Choose baby")
                }
                ToolbarItem(placement: .principal) {
                    Picker("View", selection: $mode) {
                        Text("Day").tag(JournalMode.day)
                        Text("Trends").tag(JournalMode.trends)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 160)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Settings", systemImage: "person.crop.circle") {}
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    ForEach(Sample.Kind.allCases, id: \.self) { kind in
                        Button(kind.name, systemImage: kind.symbol) {}
                            .foregroundStyle(kind.color)
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .sheet(isPresented: $feedSheet) {
            JournalFeed()
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
    }

    private var day: some View {
        VStack(alignment: .leading, spacing: 10) {
            statusStrip
            development
            timeline
        }
        .padding(.horizontal, 16)
    }

    /// Line 1: where each kind stands now. Line 2: the day so far.
    private var statusStrip: some View {
        VStack(alignment: .leading, spacing: 8) {
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 6) {
                GridRow {
                    status(.sleep, "Awake \(Sample.awakeFor)", Sample.awakeSince)
                    status(.bottle, "Bottle \(Sample.lastFeedAgo)", "next R")
                }
                GridRow {
                    status(.diaper, "Pee \(Sample.lastDiaperAgo)", "small")
                    status(.vitaminD, "Vit. D ✓", "\(Sample.vitaminDBy) \(Sample.vitaminDAt)")
                }
            }
            HStack(spacing: 0) {
                total(.sleep, Sample.sleepTotal, Sample.sleepCount)
                total(.breastfeed, Sample.feedTotal, Sample.feedCount)
                total(.diaper, Sample.diaperTotal, Sample.diaperBreakdown)
            }
            .padding(.vertical, 8)
            .background(Color(white: 0.1), in: .rect(cornerRadius: 12))
        }
    }

    private func status(_ kind: Sample.Kind, _ value: String, _ detail: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: kind.symbol).font(.caption.weight(.bold)).foregroundStyle(kind.color)
            Text(value).font(.subheadline.weight(.semibold)).layoutPriority(1)
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(kind.color.opacity(0.16), in: .capsule)
    }

    private func total(_ kind: Sample.Kind, _ value: String, _ label: String) -> some View {
        VStack(spacing: 0) {
            Text(value).font(.subheadline.weight(.bold)).monospacedDigit().foregroundStyle(kind.color).lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(label).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    private var development: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles").foregroundStyle(.mint)
            Text("\(Sample.weekNote) · \(Sample.weekNoteName)").font(.subheadline.weight(.semibold)).layoutPriority(1)
            Text("· Leap 3 in 5 days").font(.subheadline).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.tertiary)
        }
        .lineLimit(1)
    }

    private var timeline: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(Sample.dayLabel).font(.headline)
                Spacer()
                Image(systemName: "chevron.left").foregroundStyle(.secondary)
                Image(systemName: "chevron.right").foregroundStyle(.quaternary).padding(.leading, 18)
            }
            .padding(.vertical, 6)
            if feedRunning {
                entry(Sample.Event(time: "14:12", kind: .breastfeed, text: "Left 10:24 · running", by: "A"), live: true)
            }
            ForEach(Sample.timeline) { entry($0) }
        }
    }

    /// A rail of category dots, time left, who right.
    private func entry(_ event: Sample.Event, live: Bool = false) -> some View {
        HStack(spacing: 10) {
            Text(event.time).font(.footnote.weight(.medium)).monospacedDigit().foregroundStyle(.secondary).frame(
                width: 40, alignment: .trailing)
            ZStack {
                Rectangle().fill(Color(white: 0.2)).frame(width: 2)
                Image(systemName: event.kind.symbol)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(width: 24, height: 24)
                    .background(event.kind.color, in: .circle)
            }
            .frame(width: 24)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Text(event.text).font(.subheadline.weight(.semibold))
                    if live {
                        Text("LIVE").font(.caption2.weight(.heavy)).foregroundStyle(.black)
                            .padding(.horizontal, 5).padding(.vertical, 1).background(.orange, in: .capsule)
                    }
                }
                if let end = event.end {
                    Text("until \(end)\(event.note.map { " · \($0)" } ?? "")").font(.caption2).foregroundStyle(
                        .secondary)
                }
            }
            .lineLimit(1)
            Spacer()
            Text(event.by).font(.caption2.weight(.bold)).foregroundStyle(.secondary)
        }
        .frame(height: 40)
    }
}

/// The running feed, a medium sheet over the timeline (C′, D); it closes when the feed finishes.
struct JournalFeed: View {
    var tint: Color = .orange

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Label("Breastfeeding", systemImage: Sample.Kind.breastfeed.symbol).font(.headline).foregroundStyle(tint)
                Spacer()
                Text("Started \(Sample.feedStarted)").font(.subheadline).foregroundStyle(.secondary)
            }
            HStack(spacing: 20) {
                ZStack {
                    Circle().stroke(tint.opacity(0.2), lineWidth: 14)
                    // Right 8 of 18 minutes, then Left 10: the ring split by side.
                    Circle().trim(from: 0, to: 8 / 18.0).stroke(
                        tint.opacity(0.5), style: StrokeStyle(lineWidth: 14, lineCap: .butt)
                    ).rotationEffect(.degrees(-90))
                    Circle().trim(from: 8.2 / 18.0, to: 1).stroke(
                        tint, style: StrokeStyle(lineWidth: 14, lineCap: .round)
                    ).rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text(Sample.feedTimer).font(.system(.title, weight: .bold)).monospacedDigit()
                        Text("\(Sample.feedSide) side").font(.caption.weight(.semibold)).foregroundStyle(tint)
                    }
                }
                .frame(width: 140, height: 140)
                VStack(alignment: .leading, spacing: 10) {
                    Text("THIS SESSION").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    ForEach(Sample.segments, id: \.side) { segment in
                        HStack {
                            Circle().fill(segment.side == "Left" ? tint : tint.opacity(0.5)).frame(width: 8, height: 8)
                            Text(segment.side)
                            Spacer()
                            Text(segment.minutes).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                    Divider()
                    HStack {
                        Text("Total").fontWeight(.semibold)
                        Spacer()
                        Text(Sample.feedTotalRunning).monospacedDigit()
                    }
                }
                .font(.subheadline)
            }
            HStack(spacing: 10) {
                Button {
                } label: {
                    Label("Pause", systemImage: "pause.fill").frame(maxWidth: .infinity, minHeight: 30)
                }
                .buttonStyle(.bordered)
                Button {
                } label: {
                    Label("Right", systemImage: "arrow.left.arrow.right").frame(maxWidth: .infinity, minHeight: 30)
                }
                .buttonStyle(.bordered)
                Button {
                } label: {
                    Label("Finish", systemImage: "stop.fill").frame(maxWidth: .infinity, minHeight: 30)
                }
                .buttonStyle(.borderedProminent)
            }
            .controlSize(.large)
            .tint(tint)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .padding(.top, 22)
    }
}

/// Trends: the same screen, the other segment. Category chips pick the chart.
private struct JournalTrends: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                typeChip("Weight", "scalemass.fill", .green, selected: false)
                typeChip("Sleep", Sample.Kind.sleep.symbol, .indigo, selected: true)
                typeChip("Breastfeed", Sample.Kind.breastfeed.symbol, .orange, selected: false)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("SLEEP · DAILY AVERAGE").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                Text(Sample.sleepAverage).font(.system(.largeTitle, weight: .bold)).monospacedDigit().foregroundStyle(
                    .indigo)
                Text(Sample.sleepRange).font(.subheadline).foregroundStyle(.secondary)
            }
            VStack(spacing: 14) {
                Picker("Range", selection: .constant(ChartRange.seven)) {
                    ForEach(ChartRange.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                SleepBars(tint: .indigo, average: true).frame(height: 220)
            }
            .padding(14)
            .background(Color(white: 0.11), in: .rect(cornerRadius: 22))
            HStack(spacing: 12) {
                stat("Longest", "15h 6m", "Tue")
                stat("Shortest", "13h 24m", "Thu")
                stat("Sleeps / day", "4.3", "avg")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private func typeChip(_ title: String, _ symbol: String, _ color: Color, selected: Bool) -> some View {
        Label(title, systemImage: symbol)
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .foregroundStyle(selected ? .black : color)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(selected ? color : color.opacity(0.16), in: .capsule)
    }

    private func stat(_ label: String, _ value: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text(value).font(.headline).monospacedDigit().foregroundStyle(.indigo)
            Text(detail).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(white: 0.11), in: .rect(cornerRadius: 16))
    }
}
