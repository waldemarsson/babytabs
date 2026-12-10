import SwiftUI

// Direction D · "B′ × C′" (owner, 2026-12-06): B′'s top bar (glass buttons, Trends as an icon),
// development card under it, two-line status cards without kind labels, and chart selection; C′'s
// timeline, per-kind colors (toned down), bottom quick actions and a drawer for the running feed.

/// C′'s category hues, desaturated so they sit on B′'s grey cards without shouting.
extension Sample.Kind {
    var soft: Color {
        switch self {
        case .sleep: Color(red: 0.56, green: 0.58, blue: 0.94)
        case .breastfeed: Color(red: 0.95, green: 0.62, blue: 0.38)
        case .bottle: Color(red: 0.92, green: 0.77, blue: 0.42)
        case .diaper: Color(red: 0.38, green: 0.77, blue: 0.76)
        case .vitaminD: Color(red: 0.91, green: 0.52, blue: 0.66)
        }
    }
}

/// A diaper drawn as a shape: SF Symbols has none (the shipping app uses `humidity`).
nonisolated struct DiaperShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * w, y: rect.minY + y * h) }
        var path = Path()
        // Waistband straight across, sides down, leg openings curving into a narrow rounded crotch.
        path.move(to: p(0, 0.12))
        path.addLine(to: p(1, 0.12))
        path.addLine(to: p(1, 0.45))
        path.addQuadCurve(to: p(0.66, 0.9), control: p(0.7, 0.48))
        path.addQuadCurve(to: p(0.34, 0.9), control: p(0.5, 1.02))
        path.addQuadCurve(to: p(0, 0.45), control: p(0.3, 0.48))
        path.closeSubpath()
        // The fastening tabs either side of the waist.
        for x in [-0.1, 0.92] as [CGFloat] {
            path.addRoundedRect(
                in: CGRect(origin: p(x, 0.2), size: CGSize(width: 0.18 * w, height: 0.16 * h)),
                cornerSize: CGSize(width: 0.05 * w, height: 0.05 * w))
        }
        return path
    }
}

/// The diaper glyph, sized like an SF Symbol at the same point size; the waistband is a cut-out.
struct DiaperIcon: View {
    var size: CGFloat = 14

    var body: some View {
        DiaperShape()
            .overlay(alignment: .top) {
                Rectangle().frame(height: size * 0.08).offset(y: size * 0.3).blendMode(.destinationOut)
            }
            .compositingGroup()
            .frame(width: size * 1.15, height: size)
            .accessibilityLabel("Diaper")
    }
}

/// A kind's glyph: the drawn diaper for diapers, the SF Symbol otherwise.
private struct KindIcon: View {
    let kind: Sample.Kind
    var size: CGFloat = 13

    var body: some View {
        if kind == .diaper {
            DiaperIcon(size: size)
        } else {
            Image(systemName: kind.symbol).font(.system(size: size, weight: .semibold))
        }
    }
}

struct HybridToday: View {
    var feedRunning = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    header
                    development
                    tiles
                    summary
                    timeline
                }
                .padding(.horizontal, 16)
            }
            .background(Current.bg)
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .bottom) { quickActions }
        }
        .tint(.sage)
        .sheet(isPresented: .constant(feedRunning)) {
            JournalFeed(tint: Sample.Kind.breastfeed.soft)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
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
                        Text(Sample.babyName).font(.title2.bold())
                        Text("9w 3d").font(.footnote).foregroundStyle(.secondary)
                        Image(systemName: "chevron.down").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    }
                }
            }
            .tint(.primary)
            Spacer()
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    GlassIconButton(symbol: "chart.bar.xaxis", label: "Trends")
                    GlassIconButton(symbol: "person.crop.circle", label: "Settings")
                }
            }
        }
    }

    private var development: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles").font(.footnote).foregroundStyle(Color.sage)
            Text("Week 9 · \(Sample.weekNoteName)").font(.subheadline.weight(.semibold)).layoutPriority(1)
            Text("· Leap 3 in 5d").font(.subheadline).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .lineLimit(1)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Current.surfaceAlt, in: .rect(cornerRadius: 14))
    }

    /// Two lines per card, no kind label: the colored icon says which kind it is.
    private var tiles: some View {
        Grid(horizontalSpacing: 8, verticalSpacing: 8) {
            GridRow {
                tile(.sleep, "Awake \(Sample.awakeFor)", "since \(Sample.awakeSince)")
                tile(.bottle, "Bottle 120 ml", "\(Sample.lastFeedAgo) · next R")
            }
            GridRow {
                tile(.diaper, Sample.lastDiaper, Sample.lastDiaperAgo)
                tile(.vitaminD, "Given · \(Sample.vitaminDBy)", Sample.vitaminDAt)
            }
        }
    }

    private func tile(_ kind: Sample.Kind, _ value: String, _ meta: String) -> some View {
        Button {
        } label: {
            HStack(spacing: 10) {
                KindIcon(kind: kind, size: 14)
                    .foregroundStyle(kind.soft)
                    .frame(width: 30, height: 30)
                    .background(kind.soft.opacity(0.16), in: .circle)
                VStack(alignment: .leading, spacing: 1) {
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
        HStack(spacing: 0) {
            total(.sleep, Sample.sleepTotal, Sample.sleepCount)
            total(.breastfeed, Sample.feedTotal, Sample.feedCount)
            total(.diaper, Sample.diaperTotal, Sample.diaperBreakdown)
        }
        .padding(.vertical, 9)
        .background(Current.surfaceAlt, in: .rect(cornerRadius: 16))
    }

    private func total(_ kind: Sample.Kind, _ value: String, _ label: String) -> some View {
        VStack(spacing: 0) {
            Text(value).font(.subheadline.weight(.bold)).monospacedDigit().foregroundStyle(kind.soft).lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(label).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    private var timeline: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(Sample.dayLabel).font(.headline)
                Spacer()
                Image(systemName: "chevron.left").foregroundStyle(.secondary)
                Image(systemName: "chevron.right").foregroundStyle(.quaternary).padding(.leading, 18)
            }
            .padding(.vertical, 4)
            if feedRunning {
                entry(Sample.Event(time: "14:12", kind: .breastfeed, text: "Left 10:24 · running", by: "A"), live: true)
            }
            ForEach(Sample.timeline) { entry($0) }
        }
    }

    /// C′'s rail: time, a colored dot on the line, what happened, who.
    private func entry(_ event: Sample.Event, live: Bool = false) -> some View {
        HStack(spacing: 10) {
            Text(event.time).font(.footnote.weight(.medium)).monospacedDigit().foregroundStyle(.secondary).frame(
                width: 40, alignment: .trailing)
            ZStack {
                Rectangle().fill(Color.white.opacity(0.12)).frame(width: 2)
                KindIcon(kind: event.kind, size: 11)
                    .foregroundStyle(Current.bg)
                    .frame(width: 24, height: 24)
                    .background(event.kind.soft, in: .circle)
            }
            .frame(width: 24)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Text(event.text).font(.subheadline.weight(.semibold))
                    if live {
                        Text("LIVE").font(.caption2.weight(.heavy)).foregroundStyle(Current.bg)
                            .padding(.horizontal, 5).padding(.vertical, 1).background(event.kind.soft, in: .capsule)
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
                .frame(width: 20, height: 20).background(Current.surfaceAlt, in: .circle)
        }
        .frame(height: 38)
    }

    /// C′'s bottom quick actions as one glass bar: one tap logs or starts each kind.
    private var quickActions: some View {
        GlassEffectContainer {
            HStack(spacing: 0) {
                ForEach(Sample.Kind.allCases, id: \.self) { kind in
                    Button {
                    } label: {
                        KindIcon(kind: kind, size: 18)
                            .foregroundStyle(kind.soft)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(kind.name)
                }
            }
            .padding(.horizontal, 8)
            .glassEffect(.regular.interactive(), in: .capsule)
        }
        .padding(.horizontal, 40)
    }
}
