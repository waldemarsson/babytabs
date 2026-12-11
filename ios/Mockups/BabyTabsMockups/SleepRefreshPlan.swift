import SwiftUI

// Sleep Refresh captures 7–9: the visual 24-hour Sleep plan (SWF-72) in two layouts the owner picks
// from (spec D1), and the Compare / What-if state on a running nap (spec D6).

private func blockColor(_ block: SleepBlock) -> Color { block.night ? SR.night : SR.sleep }

/// 00:00–24:00 left to right: solid logged sleeps, dashed translucent predictions, the now cursor.
/// A night crossing midnight is two blocks, one at each end.
struct DayStrip: View {
    let blocks: [SleepBlock]
    let now: Int
    var height: CGFloat = 34
    var showsAxis = true

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { proxy in
                let scale = proxy.size.width / 1440
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 8).fill(SR.surfaceAlt)
                    ForEach([360, 720, 1080], id: \.self) { tick in
                        Rectangle().fill(SR.divider).frame(width: 1, height: height).offset(x: CGFloat(tick) * scale)
                    }
                    ForEach(blocks) { block in
                        let shape = RoundedRectangle(cornerRadius: 5)
                        let width = max(3, CGFloat(block.minutes) * scale)
                        Group {
                            if block.predicted {
                                shape.fill(blockColor(block).opacity(0.22))
                                    .overlay(
                                        shape.strokeBorder(
                                            blockColor(block), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3])))
                            } else {
                                shape.fill(blockColor(block))
                            }
                        }
                        .frame(width: width, height: height - 8)
                        .offset(x: CGFloat(block.start) * scale, y: 4)
                    }
                    Capsule().fill(SR.textPrimary).frame(width: 2, height: height + 8)
                        .offset(x: CGFloat(now) * scale - 1, y: -4)
                }
            }
            .frame(height: height)
            if showsAxis {
                HStack {
                    ForEach(["00", "06", "12", "18", "24"], id: \.self) { label in
                        Text(verbatim: label).font(.caption2).monospacedDigit().foregroundStyle(SR.textTertiary)
                        if label != "24" { Spacer() }
                    }
                }
            }
        }
    }
}

/// The same day on a 24-hour dial, midnight at the top.
struct DayRing: View {
    let blocks: [SleepBlock]
    let now: Int
    var size: CGFloat = 190
    private let width: CGFloat = 18

    var body: some View {
        ZStack {
            Circle().stroke(SR.surfaceAlt, lineWidth: width)
            ForEach(blocks) { block in
                let arc = Circle().trim(from: CGFloat(block.start) / 1440, to: CGFloat(block.end) / 1440)
                if block.predicted {
                    arc.stroke(blockColor(block).opacity(0.25), lineWidth: width)
                    arc.stroke(blockColor(block), style: StrokeStyle(lineWidth: 2, dash: [3, 3]))
                } else {
                    arc.stroke(blockColor(block), style: StrokeStyle(lineWidth: width, lineCap: .butt))
                }
            }
            .rotationEffect(.degrees(-90))
            ForEach(0..<4) { quarter in
                let radius = size / 2 - width - 12
                Text(verbatim: ["00", "06", "12", "18"][quarter])
                    .font(.caption2).monospacedDigit().foregroundStyle(SR.textTertiary)
                    .offset(
                        x: [0, radius, 0, -radius][quarter], y: [-radius, 0, radius, 0][quarter])
            }
            Capsule().fill(SR.textPrimary).frame(width: 3, height: width + 10)
                .offset(y: -size / 2)
                .rotationEffect(.degrees(Double(now) / 1440 * 360))
            VStack(spacing: 0) {
                Text(verbatim: hm(now)).font(.title3.weight(.bold)).monospacedDigit().foregroundStyle(SR.textPrimary)
                Text(verbatim: "Awake 1h 50m").font(.caption).foregroundStyle(SR.textSecondary)
                Text(verbatim: "Nap in 15 min").font(.caption.weight(.semibold)).foregroundStyle(SR.sleep)
            }
        }
        .frame(width: size, height: size)
    }
}

enum PlanLayout { case strip, ring, whatIf }

struct SRSleepPlan: View {
    var layout = PlanLayout.strip

    var body: some View {
        SRToday(state: layout == .whatIf ? .asleep : .awake)
            .sheet(isPresented: .constant(true)) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(verbatim: tr("Sleep plan", "Sömnplan")).font(.title3.weight(.bold))
                                .foregroundStyle(SR.textPrimary)
                            Spacer()
                            Text(verbatim: tr("Done", "Klar")).font(.subheadline.weight(.semibold))
                                .foregroundStyle(SR.sage)
                        }
                        switch layout {
                        case .strip: strip
                        case .ring: ring
                        case .whatIf: whatIf
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 22)
                }
                .scrollIndicators(.hidden)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationBackground(SR.bg)
                .interactiveDismissDisabled()
            }
    }

    // MARK: Option A

    private var strip: some View {
        Group {
            VStack(alignment: .leading, spacing: 10) {
                DayStrip(blocks: SRDay.logged + SRDay.predictedAuto, now: SRDay.now)
                legend
                splitSummary
            }
            .padding(12)
            .background(SR.surface, in: .rect(cornerRadius: 16))
            upcoming
            controls
            leapNote
            stats
        }
    }

    // MARK: Option B

    private var ring: some View {
        Group {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 14) {
                    DayRing(blocks: SRDay.logged + SRDay.predictedAuto, now: SRDay.now, size: 180)
                    splitSummary
                }
                legend
            }
            .padding(12)
            .frame(maxWidth: .infinity)
            .background(SR.surface, in: .rect(cornerRadius: 16))
            upcoming
            controls
            leapNote
            stats
        }
    }

    // MARK: What if

    private var whatIf: some View {
        let running = SleepBlock(start: SRDay.runningNapStart, end: SRDay.now)
        let autoRest = [
            SleepBlock(start: SRDay.now, end: 15 * 60, predicted: true),
            SleepBlock(start: 17 * 60 + 15, end: 17 * 60 + 45, predicted: true),
            SleepBlock(start: 19 * 60 + 45, end: 1440, night: true, predicted: true),
        ]
        let threeRest = [
            SleepBlock(start: SRDay.now, end: 15 * 60 + 30, predicted: true),
            SleepBlock(start: 19 * 60 + 15, end: 1440, night: true, predicted: true),
        ]
        return Group {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(verbatim: "Compare").font(.subheadline.weight(.semibold)).foregroundStyle(SR.textPrimary)
                    Spacer()
                    Toggle(isOn: .constant(true)) { EmptyView() }.labelsHidden().tint(SR.sleep)
                }
                compareRow(
                    "Auto (4)", detail: "wake ~15:00 · 1 more nap · bed 19:45", SRDay.logged + [running] + autoRest)
                compareRow(
                    "3 naps", detail: "longer nap, wake ~15:30 · bed 19:15", SRDay.logged + [running] + threeRest)
                legend
            }
            .padding(12)
            .background(SR.surface, in: .rect(cornerRadius: 16))
            VStack(alignment: .leading, spacing: 10) {
                Text(verbatim: "What if Elsa wakes…").font(.subheadline.weight(.semibold))
                    .foregroundStyle(SR.textPrimary)
                HStack(spacing: 8) {
                    chip("now", selected: false)
                    chip("+15m", selected: true)
                    chip("+30m", selected: false)
                }
                SRCard {
                    planRow("sun.horizon", "Wakes", "14:45", detail: "33 min nap")
                    SRCardDivider()
                    planRow("moon.zzz", "Next nap", "16:55–17:25", detail: "about 30 min")
                    SRCardDivider()
                    planRow("bed.double", "Bedtime", "19:30–20:00", detail: "unchanged")
                }
                Text(verbatim: "A preview only. Nothing is logged until you stop the sleep.")
                    .font(.caption2).foregroundStyle(SR.textTertiary)
            }
            .padding(12)
            .background(SR.surface, in: .rect(cornerRadius: 16))
        }
    }

    private func compareRow(_ title: String, detail: String, _ blocks: [SleepBlock]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(verbatim: title).font(.footnote.weight(.bold)).foregroundStyle(SR.sleep)
                Text(verbatim: detail).font(.caption).foregroundStyle(SR.textSecondary)
            }
            DayStrip(blocks: blocks, now: SRDay.now, height: 26, showsAxis: title != "Auto (4)")
        }
    }

    private func chip(_ text: String, selected: Bool) -> some View {
        Text(verbatim: text)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(selected ? SR.bg : SR.sleep)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(selected ? SR.sleep : SR.sleep.opacity(0.14), in: .capsule)
    }

    // MARK: Shared parts

    private var legend: some View {
        HStack(spacing: 12) {
            swatch(SR.night, tr("Night", "Natt"))
            swatch(SR.sleep, tr("Nap", "Tupplur"))
            HStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 3).fill(SR.sleep.opacity(0.22))
                    .overlay(
                        RoundedRectangle(cornerRadius: 3).strokeBorder(
                            SR.sleep, style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                    )
                    .frame(width: 14, height: 10)
                Text(verbatim: tr("Predicted", "Väntad"))
            }
            HStack(spacing: 4) {
                Capsule().fill(SR.textPrimary).frame(width: 2, height: 11)
                Text(verbatim: tr("Now", "Nu"))
            }
        }
        .font(.caption2)
        .foregroundStyle(SR.textSecondary)
    }

    private func swatch(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 14, height: 10)
            Text(verbatim: label)
        }
    }

    /// Today's split, as on Today's Sleep row: 6h 10m night · 2 naps 1h.
    private var splitSummary: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: tr("Today so far", "Hittills i dag")).font(.caption).foregroundStyle(SR.textSecondary)
            Text(verbatim: dur(SRDay.nightMinutes + SRDay.napMinutes))
                .font(.headline).monospacedDigit().foregroundStyle(SR.textPrimary)
            Text(
                verbatim: tr(
                    "\(dur(SRDay.nightMinutes)) night · \(SRDay.napCount) naps \(dur(SRDay.napMinutes))",
                    "\(dur(SRDay.nightMinutes)) natt · \(SRDay.napCount) tupplurar \(dur(SRDay.napMinutes))")
            )
            .font(.caption).foregroundStyle(SR.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var upcoming: some View {
        SRCard {
            planRow(
                "moon.zzz", tr("Next nap", "Nästa tupplur"),
                "\(hm(SRDay.nextNapWindow.start))–\(hm(SRDay.nextNapWindow.end))",
                detail: tr("In 15 min · about 40 min", "Om 15 min · cirka 40 min"))
            SRCardDivider()
            planRow(
                "moon.zzz", tr("Nap 4", "Tupplur 4"), "17:10–17:40",
                detail: tr("Short catnap · about 30 min", "Kort tupplur · cirka 30 min"))
            SRCardDivider()
            planRow(
                "bed.double", tr("Bedtime", "Läggdags"),
                "\(hm(SRDay.bedtimeWindow.start))–\(hm(SRDay.bedtimeWindow.end))",
                detail: tr("Target 19:45", "Mål 19:45"))
        }
    }

    private func planRow(_ symbol: String, _ title: String, _ value: String, detail: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.subheadline).foregroundStyle(SR.sleep).frame(width: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: title).font(.footnote.weight(.medium)).foregroundStyle(SR.textSecondary)
                Text(verbatim: detail).font(.caption2).foregroundStyle(SR.textTertiary)
            }
            Spacer()
            Text(verbatim: value).font(.subheadline.weight(.semibold)).monospacedDigit()
                .foregroundStyle(SR.textPrimary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    /// Preferred nap count and target bedtime (SWF-72, spec A1), stored per device.
    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(verbatim: tr("Naps per day", "Tupplurar per dag")).font(.subheadline)
                    .foregroundStyle(SR.textPrimary)
                Spacer()
            }
            Picker(selection: .constant("Auto")) {
                ForEach(["Auto", "1", "2", "3", "4"], id: \.self) { Text(verbatim: $0).tag($0) }
            } label: {
                EmptyView()
            }
            .pickerStyle(.segmented)
            SR.divider.frame(height: 1)
            HStack {
                Text(verbatim: tr("Target bedtime", "Önskad läggtid")).font(.subheadline)
                    .foregroundStyle(SR.textPrimary)
                Spacer()
                Text(verbatim: tr("Auto · 19:45", "Auto · 19:45")).font(.subheadline).monospacedDigit()
                    .foregroundStyle(SR.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.1), in: .rect(cornerRadius: 8))
            }
        }
        .padding(12)
        .background(SR.surfaceAlt, in: .rect(cornerRadius: 16))
    }

    private var leapNote: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "sparkles").font(.footnote).foregroundStyle(SR.sage)
            Text(
                verbatim: tr(
                    "Leap 3 starts in about 5 days. Naps are often shorter for a while; the plan follows what you log.",
                    "Språng 3 börjar om cirka 5 dagar. Tupplurarna blir ofta kortare ett tag; planen följer det du loggar."
                )
            )
            .font(.caption)
            .foregroundStyle(SR.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SR.sage.opacity(0.1), in: .rect(cornerRadius: 14))
    }

    private var stats: some View {
        HStack(spacing: 0) {
            stat(tr("Confidence", "Säkerhet"), tr("Medium", "Medel"))
            stat(tr("Logs", "Loggar"), tr("28 days", "28 dagar"))
            stat(tr("Accuracy", "Träffsäkerhet"), "±18 min")
        }
        .padding(.vertical, 9)
        .background(SR.surfaceAlt, in: .rect(cornerRadius: 16))
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(spacing: 0) {
            Text(verbatim: value).font(.subheadline.weight(.bold)).foregroundStyle(SR.sleep)
            Text(verbatim: label).font(.caption2).foregroundStyle(SR.textSecondary)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity)
    }
}
