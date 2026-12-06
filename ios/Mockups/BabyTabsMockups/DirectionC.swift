import SwiftUI

// Direction C · "Journal": timeline first, the Fitness / Journal idiom. The day's totals as rings
// at the top, the timeline as the main content, and a persistent Maps-style bottom sheet for
// logging that expands into whatever is running. Bold system colors per category; the current
// sage/peach palette is dropped (spec D5).

enum JournalMode: Hashable { case day, trends }

private extension Sample.Kind {
    var color: Color {
        switch self {
        case .sleep: .indigo
        case .breastfeed: .orange
        case .bottle: .yellow
        case .diaper: .teal
        case .vitaminD: .pink
        }
    }
}

private let compact = PresentationDetent.height(150)
private let running = PresentationDetent.fraction(0.6)

struct JournalHome: View {
    @State var mode: JournalMode = .day
    var feedRunning = false

    init(mode: JournalMode = .day, feedRunning: Bool = false) {
        _mode = State(initialValue: mode)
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
            .contentMargins(.bottom, 170, for: .scrollContent)
            .background(.black)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {} label: {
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
                    .frame(width: 170)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Settings", systemImage: "person.crop.circle") {}
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .sheet(isPresented: .constant(true)) {
            JournalSheet(feedRunning: feedRunning)
                .presentationDetents([compact, running, .large], selection: .constant(feedRunning ? running : compact))
                .presentationBackgroundInteraction(.enabled(upThrough: running))
                .interactiveDismissDisabled()
                .presentationDragIndicator(.visible)
        }
    }

    private var day: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Sample.weekday.uppercased()).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                Text("\(Sample.babyAge) old").font(.largeTitle.bold())
            }
            rings
            chips
            development
            timeline
        }
        .padding(.horizontal, 16)
    }

    /// Activity-style rings: today so far against the 7-day daily average.
    private var rings: some View {
        VStack(spacing: 6) {
            HStack(alignment: .top, spacing: 12) {
                ring(.sleep, progress: 0.51, value: Sample.sleepTotal, label: Sample.sleepCount)
                ring(.breastfeed, progress: 0.42, value: "3", label: "feeds · 18m · 210 ml")
                ring(.diaper, progress: 0.3, value: Sample.diaperTotal, label: Sample.diaperBreakdown)
            }
            Text("Rings fill against the 7-day daily average").font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14)
        .padding(.top, 14)
        .padding(.bottom, 10)
        .background(Color(white: 0.11), in: .rect(cornerRadius: 22))
    }

    private func ring(_ kind: Sample.Kind, progress: Double, value: String, label: String) -> some View {
        VStack(spacing: 8) {
            ZStack {
                Circle().stroke(kind.color.opacity(0.22), lineWidth: 11)
                Circle().trim(from: 0, to: progress)
                    .stroke(kind.color, style: StrokeStyle(lineWidth: 11, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: kind.symbol).font(.title3).foregroundStyle(kind.color)
            }
            .frame(width: 74, height: 74)
            Text(value).font(.title3.bold()).monospacedDigit().foregroundStyle(kind.color)
            Text(label).font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center).lineLimit(2)
        }
        .frame(maxWidth: .infinity)
    }

    /// The "now" facts as one scrolling row of chips.
    private var chips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                chip(.sleep, "Awake \(Sample.awakeFor)")
                chip(.bottle, "Fed \(Sample.lastFeedAgo)")
                chip(.breastfeed, "Next: \(Sample.nextBreast)")
                chip(.diaper, "Diaper \(Sample.lastDiaperAgo)")
                chip(.vitaminD, "Vit. D ✓ \(Sample.vitaminDAt)")
            }
        }
        .scrollIndicators(.hidden)
    }

    private func chip(_ kind: Sample.Kind, _ text: String) -> some View {
        Label(text, systemImage: kind.symbol)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(kind.color)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(kind.color.opacity(0.16), in: .capsule)
    }

    private var development: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles").foregroundStyle(.mint)
            Text("\(Sample.weekNote) · \(Sample.weekNoteName)").font(.subheadline.weight(.semibold))
            Text("· Leap 3 in 5 days").font(.subheadline).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.tertiary)
        }
        .lineLimit(1)
    }

    private var timeline: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Timeline").font(.title2.bold())
                Spacer()
                Image(systemName: "chevron.left").foregroundStyle(.secondary)
                Text(Sample.dayLabel).font(.subheadline.weight(.semibold)).padding(.horizontal, 6)
                Image(systemName: "chevron.right").foregroundStyle(.quaternary)
            }
            .padding(.bottom, 10)
            if feedRunning {
                entry(Sample.Event(time: "14:12", kind: .breastfeed, text: "Breastfeeding · Left 10:24", by: "A"), live: true)
            }
            ForEach(Sample.timeline) { entry($0) }
        }
    }

    private func entry(_ event: Sample.Event, live: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(event.time).font(.footnote.weight(.medium)).monospacedDigit().foregroundStyle(.secondary).frame(width: 42, alignment: .trailing).padding(.top, 12)
            VStack(spacing: 0) {
                Rectangle().fill(Color(white: 0.2)).frame(width: 2, height: 10)
                Image(systemName: event.kind.symbol)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(width: 30, height: 30)
                    .background(event.kind.color, in: .circle)
                Rectangle().fill(Color(white: 0.2)).frame(width: 2).frame(maxHeight: .infinity)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(event.kind.name).font(.caption.weight(.bold)).foregroundStyle(event.kind.color)
                Text(event.text).font(.body.weight(.semibold))
                if let end = event.end {
                    Text("until \(end)\(event.note.map { " · \($0)" } ?? "")").font(.caption).foregroundStyle(.secondary)
                }
                if live {
                    Text("LIVE").font(.caption2.weight(.heavy)).foregroundStyle(.black).padding(.horizontal, 6).padding(.vertical, 2).background(.orange, in: .capsule)
                }
            }
            .padding(.top, 8)
            Spacer()
            Text(event.by).font(.caption.weight(.bold)).foregroundStyle(.secondary)
                .frame(width: 24, height: 24).background(Color(white: 0.15), in: .circle).padding(.top, 10)
        }
        .frame(minHeight: 62)
    }
}

/// The persistent sheet: quick log at its compact detent; the running feed when one runs.
private struct JournalSheet: View {
    let feedRunning: Bool

    var body: some View {
        VStack(spacing: 14) {
            if feedRunning { feed } else { quickLog }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .padding(.top, 18)
    }

    private var quickLog: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Log").font(.headline)
            HStack(spacing: 10) {
                ForEach(Sample.Kind.allCases, id: \.self) { kind in
                    VStack(spacing: 5) {
                        Image(systemName: kind.symbol)
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.black)
                            .frame(width: 50, height: 50)
                            .background(kind.color, in: .circle)
                        Text(kind == .vitaminD ? "Vit. D" : kind.name).font(.caption2.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private var feed: some View {
        VStack(spacing: 16) {
            HStack {
                Label("Breastfeeding", systemImage: Sample.Kind.breastfeed.symbol).font(.headline).foregroundStyle(.orange)
                Spacer()
                Text("Started \(Sample.feedStarted)").font(.subheadline).foregroundStyle(.secondary)
            }
            HStack(spacing: 20) {
                ZStack {
                    Circle().stroke(Color.orange.opacity(0.2), lineWidth: 14)
                    // Right 8 of 18 minutes, then Left 10: the ring split by side.
                    Circle().trim(from: 0, to: 8 / 18.0).stroke(Color.orange.opacity(0.5), style: StrokeStyle(lineWidth: 14, lineCap: .butt)).rotationEffect(.degrees(-90))
                    Circle().trim(from: 8.2 / 18.0, to: 1).stroke(Color.orange, style: StrokeStyle(lineWidth: 14, lineCap: .round)).rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text(Sample.feedTimer).font(.system(size: 34, weight: .bold)).monospacedDigit()
                        Text("\(Sample.feedSide) side").font(.caption.weight(.semibold)).foregroundStyle(.orange)
                    }
                }
                .frame(width: 150, height: 150)
                VStack(alignment: .leading, spacing: 10) {
                    Text("THIS SESSION").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    ForEach(Sample.segments, id: \.side) { segment in
                        HStack {
                            Circle().fill(segment.side == "Left" ? Color.orange : Color.orange.opacity(0.5)).frame(width: 8, height: 8)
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
                Button {} label: { Label("Pause", systemImage: "pause.fill").frame(maxWidth: .infinity, minHeight: 30) }
                    .buttonStyle(.bordered)
                Button {} label: { Label("Right", systemImage: "arrow.left.arrow.right").frame(maxWidth: .infinity, minHeight: 30) }
                    .buttonStyle(.bordered)
                Button {} label: { Label("Finish", systemImage: "stop.fill").frame(maxWidth: .infinity, minHeight: 30) }
                    .buttonStyle(.borderedProminent)
            }
            .controlSize(.large)
            .tint(.orange)
        }
    }
}

/// Trends: the same screen, the other segment. Category chips pick the chart.
private struct JournalTrends: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 8) {
                typeChip("Weight", "scalemass.fill", .green, selected: false)
                typeChip("Sleep", Sample.Kind.sleep.symbol, .indigo, selected: true)
                typeChip("Breastfeed", Sample.Kind.breastfeed.symbol, .orange, selected: false)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("SLEEP · DAILY AVERAGE").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                Text(Sample.sleepAverage).font(.system(size: 40, weight: .bold)).monospacedDigit().foregroundStyle(.indigo)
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
