import SwiftUI

// Direction B · "Glass": Liquid Glass forward. A dark sage-tinted backdrop, widget-like tiles,
// a Live Activity-style hero for whatever is running, glass toolbar buttons and a floating glass
// quick-log bar. SF Pro Rounded throughout.

/// The tinted backdrop the glass refracts; glass over flat black reads as plain grey.
private struct GlassBackdrop: View {
    var body: some View {
        ZStack {
            Color(red: 0.035, green: 0.055, blue: 0.05)
            Circle().fill(Color.sage.opacity(0.35)).frame(width: 420).blur(radius: 120).offset(x: -140, y: -360)
            Circle().fill(Color.peach.opacity(0.18)).frame(width: 360).blur(radius: 120).offset(x: 170, y: 80)
            Circle().fill(Color.sage.opacity(0.18)).frame(width: 380).blur(radius: 130).offset(x: -120, y: 420)
        }
        .ignoresSafeArea()
    }
}

/// A widget-like tile: glass on the backdrop, continuous corners.
private extension View {
    func widget(_ radius: CGFloat = 26, tint: Color? = nil) -> some View {
        padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(tint.map { .regular.tint($0.opacity(0.35)) } ?? .regular, in: .rect(cornerRadius: radius))
    }
}

/// Today's palette, kept: sage for sleep, peach for feeds, lavender for vitamin D.
private func glassTint(_ kind: Sample.Kind) -> Color {
    switch kind {
    case .sleep: .sage
    case .breastfeed, .bottle: .peach
    case .diaper: .secondary
    case .vitaminD: Color(red: 0.79, green: 0.61, blue: 0.84)
    }
}

private struct GlassIconButton: View {
    let symbol: String
    let label: String

    var body: some View {
        Button {} label: {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).frame(width: 30, height: 30)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .accessibilityLabel(label)
    }
}

struct GlassToday: View {
    var body: some View {
        ZStack(alignment: .bottom) {
            GlassBackdrop()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    hero
                    tiles
                    summary
                    development
                    timeline
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 110)
            }
            .scrollIndicators(.hidden)
            QuickLogBar()
        }
        .fontDesign(.rounded)
        .tint(.sage)
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 0) {
                Text(Sample.greeting).font(.subheadline).foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    Text(Sample.babyName).font(.largeTitle.bold())
                    Image(systemName: "chevron.down.circle.fill").font(.title3).foregroundStyle(.secondary)
                }
                Text(Sample.babyAge).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            }
            Spacer()
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    GlassIconButton(symbol: "chart.bar.xaxis", label: "Charts")
                    GlassIconButton(symbol: "sparkles", label: "Development")
                    GlassIconButton(symbol: "person.crop.circle", label: "Settings")
                }
            }
        }
        .padding(.top, 8)
    }

    /// Live Activity-style: the state that matters right now, big and glanceable.
    private var hero: some View {
        HStack(spacing: 14) {
            Image(systemName: "sun.max.fill")
                .font(.title2)
                .foregroundStyle(Color.sage)
                .frame(width: 52, height: 52)
                .glassEffect(.regular.tint(Color.sage.opacity(0.3)), in: .circle)
            VStack(alignment: .leading, spacing: 0) {
                Text("Awake").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                Text(Sample.awakeFor).font(.system(.largeTitle, design: .rounded).weight(.bold)).monospacedDigit()
                Text("since \(Sample.awakeSince) · last sleep 1h 0m").font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button {} label: {
                Label("Sleep", systemImage: "moon.zzz.fill").font(.subheadline.weight(.bold))
            }
            .buttonStyle(.glassProminent)
            .tint(.sage)
        }
        .padding(18)
        .glassEffect(.regular.tint(Color.sage.opacity(0.18)), in: .rect(cornerRadius: 32))
    }

    private var tiles: some View {
        Grid(horizontalSpacing: 12, verticalSpacing: 12) {
            GridRow {
                tile(.bottle, "Last feed", Sample.lastFeed, Sample.lastFeedAgo)
                tile(.breastfeed, "Next breast", Sample.nextBreast, "suggested start", accent: true)
            }
            GridRow {
                tile(.diaper, "Diaper", Sample.lastDiaper, Sample.lastDiaperAgo)
                tile(.vitaminD, "Vitamin D", "Given ✓", "\(Sample.vitaminDBy) · \(Sample.vitaminDAt)")
            }
        }
    }

    private func tile(_ kind: Sample.Kind, _ label: String, _ value: String, _ meta: String, accent: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: kind.symbol).font(.footnote).foregroundStyle(glassTint(kind))
                Text(label).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            Text(value).font(.title3.weight(.bold)).lineLimit(1).minimumScaleFactor(0.8)
            Text(meta).font(.caption).foregroundStyle(.secondary)
        }
        .widget(24, tint: accent ? .sage : nil)
    }

    private var summary: some View {
        HStack(spacing: 0) {
            stat(Sample.sleepTotal, Sample.sleepCount, "moon.zzz.fill")
            Divider().frame(height: 36)
            stat(Sample.feedTotal, Sample.feedCount, "waterbottle.fill")
            Divider().frame(height: 36)
            stat(Sample.diaperTotal, Sample.diaperBreakdown, "humidity.fill")
        }
        .widget(24)
    }

    private func stat(_ value: String, _ label: String, _ symbol: String) -> some View {
        VStack(spacing: 3) {
            Image(systemName: symbol).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    private var development: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(Sample.weekNote.uppercased()) · \(Sample.weekNoteName)").font(.subheadline.weight(.semibold))
                Text(Sample.leap).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .widget(22)
    }

    private var timeline: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "chevron.left").foregroundStyle(.secondary)
                Spacer()
                Text(Sample.dayLabel).font(.headline)
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.quaternary)
            }
            ForEach(Sample.timeline.prefix(5)) { event in
                HStack(spacing: 10) {
                    Text(event.time).font(.footnote).monospacedDigit().foregroundStyle(.secondary).frame(width: 42, alignment: .leading)
                    Image(systemName: event.kind.symbol).font(.caption).foregroundStyle(glassTint(event.kind))
                        .frame(width: 26, height: 26).glassEffect(in: .circle)
                    Text(event.text).font(.subheadline).lineLimit(1)
                    Spacer()
                    Text(event.by).font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                }
            }
            Text("Show all 8").font(.footnote.weight(.semibold)).foregroundStyle(Color.sage).frame(maxWidth: .infinity)
        }
        .widget(26)
    }
}

/// The floating glass dock: every log one tap away, without leaving Today.
private struct QuickLogBar: View {
    var body: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 6) {
                item("Sleep", "moon.zzz.fill")
                item("Breast", "circle.circle.fill")
                item("Bottle", "waterbottle.fill")
                item("Diaper", "humidity.fill")
                item("Vit. D", "sun.max.fill")
            }
            .padding(6)
            .glassEffect(.regular.interactive(), in: .capsule)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 4)
    }

    private func item(_ title: String, _ symbol: String) -> some View {
        Button {} label: {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 18, weight: .semibold))
                Text(title).font(.caption2.weight(.semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 48)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }
}

struct GlassBreastfeed: View {
    var body: some View {
        ZStack {
            GlassBackdrop()
            VStack(spacing: 18) {
                HStack {
                    GlassIconButton(symbol: "chevron.left", label: "Back")
                    Spacer()
                    Text("Breastfeeding").font(.headline)
                    Spacer()
                    GlassIconButton(symbol: "ellipsis", label: "More")
                }

                // Live Activity hero: side, timer, segment bar.
                VStack(spacing: 14) {
                    HStack {
                        Label("Feeding", systemImage: "circle.circle.fill").font(.subheadline.weight(.semibold)).foregroundStyle(Color.peach)
                        Spacer()
                        Text("Started \(Sample.feedStarted)").font(.subheadline).foregroundStyle(.secondary)
                    }
                    Text(Sample.feedTimer)
                        .font(.system(size: 84, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text("\(Sample.feedSide) side · \(Sample.feedTotalRunning) in total").font(.headline).foregroundStyle(.secondary)
                    GeometryReader { geo in
                        HStack(spacing: 4) {
                            Capsule().fill(Color.peach.opacity(0.45)).frame(width: geo.size.width * 8 / 18)
                            Capsule().fill(Color.peach)
                        }
                    }
                    .frame(height: 10)
                    HStack {
                        Text("Right 8 min").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Text("Left 10 min").font(.caption.weight(.semibold))
                    }
                }
                .padding(22)
                .glassEffect(.regular.tint(Color.peach.opacity(0.16)), in: .rect(cornerRadius: 36))

                // The side switch as two glass halves; the current one lit.
                GlassEffectContainer(spacing: 12) {
                    HStack(spacing: 12) {
                        sideButton("Left", current: true)
                        sideButton("Right", current: false)
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("This session").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    ForEach(Sample.segments, id: \.side) { segment in
                        HStack {
                            Text(segment.side)
                            Spacer()
                            Text(segment.minutes).monospacedDigit()
                        }
                        .font(.body)
                    }
                }
                .widget(24)

                Spacer()

                GlassEffectContainer(spacing: 24) {
                    HStack(spacing: 28) {
                        control("pause.fill", "Pause", prominent: false)
                        control("stop.fill", "Finish", prominent: true)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
        .fontDesign(.rounded)
        .tint(.sage)
    }

    private func sideButton(_ side: String, current: Bool) -> some View {
        Button {} label: {
            VStack(spacing: 2) {
                Text(side).font(.title3.bold())
                Text(current ? "Current" : "Switch").font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 64)
        }
        .buttonStyle(.plain)
        .glassEffect(current ? .regular.tint(Color.peach.opacity(0.45)).interactive() : .regular.interactive(), in: .rect(cornerRadius: 24))
    }

    private func control(_ symbol: String, _ label: String, prominent: Bool) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 28, weight: .bold))
                .frame(width: 76, height: 76)
                .glassEffect(prominent ? .regular.tint(Color.sage.opacity(0.8)).interactive() : .regular.interactive(), in: .circle)
            Text(label).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
        }
    }
}

struct GlassCharts: View {
    var body: some View {
        ZStack {
            GlassBackdrop()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        GlassIconButton(symbol: "chevron.left", label: "Back")
                        Spacer()
                        GlassIconButton(symbol: "plus", label: "Add weight")
                    }
                    Text("Charts").font(.largeTitle.bold())

                    GlassEffectContainer(spacing: 6) {
                        HStack(spacing: 6) {
                            ForEach(ChartType.allCases) { type in
                                Text(type.rawValue)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(type == .sleep ? .primary : .secondary)
                                    .frame(maxWidth: .infinity, minHeight: 40)
                                    .glassEffect(type == .sleep ? .regular.tint(Color.sage.opacity(0.55)) : .regular, in: .capsule)
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Label("Sleep · daily average", systemImage: "moon.zzz.fill").font(.subheadline.weight(.semibold)).foregroundStyle(Color.sage)
                        Text(Sample.sleepAverage).font(.system(size: 44, weight: .bold, design: .rounded)).monospacedDigit()
                        Text(Sample.sleepRange).font(.subheadline).foregroundStyle(.secondary)
                    }
                    .widget(28)

                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 6) {
                            ForEach(ChartRange.allCases) { range in
                                Text(range.rawValue)
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 12).padding(.vertical, 6)
                                    .glassEffect(range == .seven ? .regular.tint(Color.sage.opacity(0.55)) : .regular, in: .capsule)
                            }
                        }
                        SleepBars(tint: .sage, average: true).frame(height: 240)
                    }
                    .widget(28)

                    HStack(spacing: 12) {
                        mini("Longest", "15h 6m", "Tue, Dec 2")
                        mini("Shortest", "13h 24m", "Thu, Dec 4")
                    }
                }
                .padding(.horizontal, 16)
            }
        }
        .fontDesign(.rounded)
        .tint(.sage)
    }

    private func mini(_ label: String, _ value: String, _ day: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text(value).font(.title3.bold()).monospacedDigit()
            Text(day).font(.caption).foregroundStyle(.secondary)
        }
        .widget(22)
    }
}
