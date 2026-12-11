import SwiftUI

// Direction B′ · "Current, made native": today's stacked cards and sage/peach palette, rebuilt
// from system parts — SF Pro instead of Inter, glass toolbar buttons, native menus, pickers and
// button styles, tighter spacing. The smallest change from the shipping app.

/// The shipping app's tokens (`ios/BabyTabs/Theme/Theme.swift`), copied: the mockups don't link it.
enum Current {
    static let bg = Color(red: 0x15 / 255, green: 0x17 / 255, blue: 0x1a / 255)
    static let surface = Color(red: 0x1e / 255, green: 0x21 / 255, blue: 0x24 / 255)
    static let surfaceAlt = Color(red: 0x26 / 255, green: 0x2a / 255, blue: 0x2e / 255)
    static let sageOn = Color(red: 0x12 / 255, green: 0x20 / 255, blue: 0x1a / 255)
    static let lavender = Color(red: 0xc9 / 255, green: 0x9b / 255, blue: 0xd6 / 255)

    static func tint(_ kind: Sample.Kind) -> Color {
        switch kind {
        case .sleep: .sage
        case .breastfeed, .bottle: .peach
        case .diaper: .secondary
        case .vitaminD: lavender
        }
    }
}

struct GlassIconButton: View {
    let symbol: String
    let label: String

    var body: some View {
        Button {
        } label: {
            Image(systemName: symbol).font(.body.weight(.semibold)).frame(width: 24, height: 24)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .accessibilityLabel(label)
    }
}

struct NativeToday: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                header
                development
                tiles
                summary
                daySwitcher
                timeline
            }
            .padding(.horizontal, 16)
        }
        .background(Current.bg)
        .tint(.sage)
    }

    private var header: some View {
        HStack {
            Menu {
                Button("Elsa", systemImage: "checkmark") {}
                Button("Add baby", systemImage: "plus") {}
            } label: {
                VStack(alignment: .leading, spacing: 0) {
                    Text(Sample.greeting).font(.footnote).foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(Sample.babyName).font(.title2.bold()).foregroundStyle(.primary)
                        Text("9w 3d").font(.footnote).foregroundStyle(.secondary)
                        Image(systemName: "chevron.down").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    }
                }
            }
            .tint(.primary)
            Spacer()
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    GlassIconButton(symbol: "sparkles", label: "Development")
                    GlassIconButton(symbol: "chart.xyaxis.line", label: "Charts")
                    GlassIconButton(symbol: "person.crop.circle", label: "Settings")
                }
            }
        }
    }

    private var development: some View {
        HStack(spacing: 8) {
            Text("WEEK 9").font(.caption.weight(.bold)).foregroundStyle(Color.sage)
            Text(Sample.weekNoteName).font(.subheadline.weight(.semibold))
            Text("· Leap 3 in 5 days").font(.subheadline).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .lineLimit(1)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Current.surfaceAlt, in: .rect(cornerRadius: 14))
    }

    /// The 2×2 status grid; each tile is also its one-tap log action, as in the shipping app.
    private var tiles: some View {
        Grid(horizontalSpacing: 8, verticalSpacing: 8) {
            GridRow {
                tile(.sleep, "Sleep", "Awake", "\(Sample.awakeFor) · since \(Sample.awakeSince)")
                tile(.bottle, "Feed", "Bottle 120 ml", "\(Sample.lastFeedAgo) · next R")
            }
            GridRow {
                tile(.diaper, "Diaper", Sample.lastDiaper, Sample.lastDiaperAgo)
                tile(.vitaminD, "Vitamin D", Sample.vitaminDBy, Sample.vitaminDAt)
            }
        }
    }

    private func tile(_ kind: Sample.Kind, _ label: String, _ value: String, _ meta: String) -> some View {
        Button {
        } label: {
            HStack(spacing: 8) {
                Image(systemName: kind.symbol)
                    .font(.footnote)
                    .foregroundStyle(Current.tint(kind))
                    .frame(width: 26, height: 26)
                    .background(.white.opacity(0.08), in: .circle)
                VStack(alignment: .leading, spacing: 0) {
                    Text(label).font(.caption2.weight(.bold)).textCase(.uppercase).foregroundStyle(.secondary)
                    Text(value).font(.subheadline.weight(.semibold))
                    Text(meta).font(.caption).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(9)
            .frame(maxWidth: .infinity)
            .background(Current.surfaceAlt, in: .rect(cornerRadius: 16))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private var summary: some View {
        VStack(spacing: 6) {
            summaryRow(.sleep, "Sleep", Sample.sleepCount, Sample.sleepTotal)
            summaryRow(.bottle, "Feed", Sample.feedCount, Sample.feedTotal)
            summaryRow(.diaper, "Diapers", Sample.diaperBreakdown, Sample.diaperTotal)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Current.surfaceAlt, in: .rect(cornerRadius: 16))
    }

    private func summaryRow(_ kind: Sample.Kind, _ label: String, _ breakdown: String, _ total: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: kind.symbol).font(.caption).foregroundStyle(Current.tint(kind)).frame(width: 16)
            Text(label).font(.subheadline).foregroundStyle(.secondary)
            Text(breakdown).font(.caption).foregroundStyle(.tertiary)
            Spacer()
            Text(total).font(.subheadline.weight(.semibold)).monospacedDigit()
        }
    }

    private var daySwitcher: some View {
        HStack {
            Button("Previous day", systemImage: "chevron.left") {}
            Spacer()
            Text(Sample.dayLabel).font(.headline)
            Spacer()
            Button("Next day", systemImage: "chevron.right") {}.disabled(true)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
    }

    private var timeline: some View {
        VStack(spacing: 0) {
            ForEach(Array(Sample.timeline.enumerated()), id: \.element.id) { index, event in
                if index > 0 { Divider() }
                HStack(spacing: 10) {
                    Text(event.end.map { "\(event.time)–\($0)" } ?? event.time)
                        .font(.footnote).monospacedDigit().foregroundStyle(.secondary)
                        .frame(width: 84, alignment: .leading)
                    Image(systemName: event.kind.symbol)
                        .font(.caption2)
                        .foregroundStyle(Current.tint(event.kind))
                        .frame(width: 24, height: 24)
                        .background(Current.tint(event.kind).opacity(0.14), in: .circle)
                    Text(event.text).font(.subheadline).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(event.by).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        .frame(width: 20, height: 20).background(Current.surfaceAlt, in: .circle)
                }
                .padding(.vertical, 7)
                .contextMenu {
                    Button("Edit", systemImage: "pencil") {}
                    Button("Delete", systemImage: "trash", role: .destructive) {}
                }
            }
        }
    }
}

struct NativeBreastfeed: View {
    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                VStack(spacing: 4) {
                    Text("Current side").font(.subheadline).foregroundStyle(.secondary)
                    Text("\(Sample.feedSide) · \(Sample.feedTimer)")
                        .font(.system(.largeTitle, weight: .heavy))
                        .monospacedDigit()
                }
                .frame(maxWidth: .infinity)
                .padding(22)
                .background(Current.surface, in: .rect(cornerRadius: 22))

                VStack(alignment: .leading, spacing: 8) {
                    Text("This session").font(.caption.weight(.bold)).textCase(.uppercase).foregroundStyle(.secondary)
                    ForEach(Sample.segments, id: \.side) { segment in
                        LabeledContent(segment.side, value: segment.minutes)
                    }
                }
                .padding(14)
                .background(Current.surfaceAlt, in: .rect(cornerRadius: 16))

                Spacer()

                Button {
                } label: {
                    Text("Pause").foregroundStyle(Current.sageOn).fontWeight(.semibold).frame(
                        maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.borderedProminent)
                HStack(spacing: 10) {
                    Button {
                    } label: {
                        Text("Switch to \(Sample.feedOtherSide)").frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .buttonStyle(.bordered)
                    Button {
                    } label: {
                        Text("Finish").foregroundStyle(Current.sageOn).fontWeight(.semibold).frame(
                            maxWidth: .infinity, minHeight: 36)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .foregroundStyle(.primary)
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
            .background(Current.bg)
            .navigationTitle("Breastfeeding")
            .navigationSubtitle("Total \(Sample.feedTotalRunning) · started \(Sample.feedStarted)")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Back", systemImage: "chevron.left") {}
                }
            }
        }
        .tint(.sage)
    }
}

struct NativeCharts: View {
    var tint: Color = .sage
    @State private var type: ChartType = .sleep
    @State private var range: ChartRange = .seven

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("Chart", selection: $type) {
                        ForEach(ChartType.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Sleep").font(.headline)
                            Spacer()
                            Text("avg \(Sample.sleepAverage)").font(.subheadline).foregroundStyle(.secondary)
                        }
                        Picker("Range", selection: $range) {
                            ForEach(ChartRange.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        SleepBars(tint: tint).frame(height: 220)
                    }
                    .padding(16)
                    .background(Current.surface, in: .rect(cornerRadius: 22))
                }
                .padding(.horizontal, 16)
            }
            .background(Current.bg)
            .navigationTitle("Charts")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Back", systemImage: "chevron.left") {}
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add weight", systemImage: "plus") {}
                }
            }
        }
        .tint(.sage)
    }
}
