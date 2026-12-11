import Charts
import SwiftUI

// Sleep Refresh captures 10–11: the Sleep tab of Trends (SWF-70) with the 24-hour Sleep Pattern
// raster, the KPI strip and Nap vs Night daily bars, on the shipping chart card's look
// (`ChartsViews.swift` `HistoryCard`).

struct SRCharts: View {
    var scrolled = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if scrolled {
                    totalsCard
                    kpis
                } else {
                    patternCard
                    kpis
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
        }
        .scrollIndicators(.hidden)
        .background(SR.bg)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "chevron.left").font(.body.weight(.semibold)).foregroundStyle(SR.textPrimary)
                    .frame(width: 44, height: 44)
                    .glassEffect(.regular.interactive(), in: .circle)
                Spacer()
            }
            Text(verbatim: tr("Trends", "Trender")).font(.title2.weight(.bold)).foregroundStyle(SR.textPrimary)
            Picker(selection: .constant(1)) {
                Text(verbatim: tr("Weight", "Vikt")).tag(0)
                Text(verbatim: tr("Sleep", "Sömn")).tag(1)
                Text(verbatim: tr("Feeds", "Mat")).tag(2)
            } label: {
                EmptyView()
            }
            .pickerStyle(.segmented)
        }
    }

    private func range(_ labels: [String], selected: Int) -> some View {
        Picker(selection: .constant(selected)) {
            ForEach(Array(labels.enumerated()), id: \.offset) { index, label in Text(verbatim: label).tag(index) }
        } label: {
            EmptyView()
        }
        .pickerStyle(.segmented)
    }

    private func card<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: title).font(.headline).foregroundStyle(SR.textPrimary)
            content()
        }
        .padding(16)
        .background(SR.surface, in: .rect(cornerRadius: 24))
    }

    // MARK: Pattern

    private struct Cell: Identifiable {
        let id = UUID()
        /// Rows count up from today at the bottom.
        let row: Int
        let block: SleepBlock
    }

    private var patternDays: [Int] { Array((SRHistory.today - 13)...SRHistory.today) }

    private var patternCard: some View {
        let cells = patternDays.flatMap { i in SRHistory.days[i].map { Cell(row: SRHistory.today - i, block: $0) } }
        return card(tr("Sleep pattern", "Sömnmönster")) {
            range([tr("7 days", "7 dagar"), tr("14 days", "14 dagar"), tr("30 days", "30 dagar")], selected: 1)
            Chart(cells) { cell in
                RectangleMark(
                    xStart: .value("Start", Double(cell.block.start) / 60),
                    xEnd: .value("End", Double(cell.block.end) / 60),
                    yStart: .value("Row", Double(cell.row) - 0.36),
                    yEnd: .value("Row", Double(cell.row) + 0.36)
                )
                .foregroundStyle(cell.block.night ? SR.night : SR.sleep)
                .clipShape(.rect(cornerRadius: 2))
            }
            .chartXScale(domain: 0...24)
            .chartYScale(domain: -0.5...13.5)
            .chartXAxis {
                AxisMarks(values: [0, 6, 12, 18, 24]) { value in
                    AxisGridLine().foregroundStyle(SR.divider)
                    AxisValueLabel {
                        if let hour = value.as(Int.self) {
                            Text(verbatim: String(format: "%02d", hour)).font(.caption2).foregroundStyle(
                                SR.textTertiary)
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: Array(stride(from: 0, through: 13, by: 1))) { value in
                    AxisValueLabel {
                        if let row = value.as(Int.self) {
                            Text(verbatim: SRHistory.label(SRHistory.today - row)).font(.caption2)
                                .foregroundStyle(SR.textTertiary)
                        }
                    }
                }
            }
            .frame(height: 250)
            HStack(spacing: 12) {
                legendSwatch(SR.night, tr("Night", "Natt"))
                legendSwatch(SR.sleep, tr("Naps", "Tupplurar"))
                Spacer()
                Text(verbatim: tr("Nov 29: nothing logged", "29 nov: inget loggat"))
                    .font(.caption2).foregroundStyle(SR.textTertiary)
            }
        }
    }

    private func legendSwatch(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 12, height: 9)
            Text(verbatim: label).font(.caption2).foregroundStyle(SR.textSecondary)
        }
    }

    // MARK: KPIs

    private var kpis: some View {
        let night = SRHistory.averageNight
        let naps = SRHistory.averageNaps
        let total = SRHistory.averageTotal
        let share = Int((Double(night) / Double(total) * 100).rounded())
        return VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: tr("Last 14 days", "Senaste 14 dagarna")).font(.footnote.weight(.semibold))
                .foregroundStyle(SR.textSecondary)
            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow {
                    kpi(tr("24h average", "Per dygn"), dur(total), tr("typical 14–17h", "typiskt 14–17 h"))
                    kpi(
                        tr("Night", "Natt"), dur(night),
                        tr("naps \(dur(naps)) · \(share)%", "dag \(dur(naps)) · \(share) %"))
                    kpi(
                        tr("Wakings", "Uppvak"), String(format: "%.1f", SRHistory.wakingsPerNight),
                        tr("per night", "per natt"))
                }
                GridRow {
                    kpi(
                        tr("Longest", "Längsta"), dur(SRHistory.longestStretch),
                        tr("overnight stretch", "sömn på natten"))
                    kpi(tr("Bedtime", "Läggning"), hm(SRHistory.medianBedtime), tr("median", "median"))
                    kpi(tr("Morning", "Morgon"), hm(SRHistory.medianWake), tr("median wake", "median"))
                }
            }
        }
    }

    private func kpi(_ label: String, _ value: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: label).font(.caption).foregroundStyle(SR.textSecondary)
            Text(verbatim: value).font(.subheadline.weight(.bold)).monospacedDigit().foregroundStyle(SR.sleep)
            Text(verbatim: detail).font(.caption2).foregroundStyle(SR.textTertiary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(SR.surfaceAlt, in: .rect(cornerRadius: 16))
    }

    // MARK: Totals

    private struct Part: Identifiable {
        let id = UUID()
        let day: Int
        let kind: String
        let hours: Double
    }

    private var totalsCard: some View {
        let days = Array(0...SRHistory.today)
        let parts = days.flatMap { i in
            [
                Part(day: i, kind: "Night", hours: Double(SRHistory.night(i)) / 60),
                Part(day: i, kind: "Naps", hours: Double(SRHistory.naps(i)) / 60),
            ]
        }
        let average = days.compactMap { i in SRHistory.rollingAverage(i).map { (day: i, hours: $0 / 60) } }
        return card("Night and naps per day") {
            range(["7 days", "30 days", "90 days"], selected: 1)
            Chart {
                RectangleMark(
                    xStart: .value("From", -0.5), xEnd: .value("To", Double(SRHistory.today) + 0.5),
                    yStart: .value("Low", SRHistory.typical.lowerBound),
                    yEnd: .value("High", SRHistory.typical.upperBound)
                )
                .foregroundStyle(SR.sage.opacity(0.1))
                ForEach(parts) { part in
                    BarMark(x: .value("Day", part.day), y: .value("Hours", part.hours), width: .fixed(7))
                        .foregroundStyle(by: .value("Kind", part.kind))
                }
                ForEach(average, id: \.day) { point in
                    LineMark(x: .value("Day", point.day), y: .value("Average", point.hours))
                        .foregroundStyle(SR.textPrimary.opacity(0.8))
                        .lineStyle(StrokeStyle(lineWidth: 2))
                        .interpolationMethod(.monotone)
                }
            }
            .chartForegroundStyleScale(["Night": SR.night, "Naps": SR.sleep])
            .chartLegend(.hidden)
            .chartXScale(domain: -0.5...(Double(SRHistory.today) + 0.5))
            .chartYScale(domain: 0...18)
            .chartXAxis {
                AxisMarks(values: [1, 8, 15, 22, 29]) { value in
                    AxisValueLabel {
                        if let day = value.as(Int.self) {
                            Text(verbatim: SRHistory.label(day)).font(.caption2).foregroundStyle(SR.textTertiary)
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: [0, 6, 12, 18]) { value in
                    AxisGridLine().foregroundStyle(SR.divider)
                    AxisValueLabel {
                        if let hours = value.as(Int.self) {
                            Text(verbatim: "\(hours)h").font(.caption2).foregroundStyle(SR.textTertiary)
                        }
                    }
                }
            }
            .frame(height: 230)
            HStack(spacing: 12) {
                legendSwatch(SR.night, "Night")
                legendSwatch(SR.sleep, "Naps")
                HStack(spacing: 4) {
                    Capsule().fill(SR.textPrimary.opacity(0.8)).frame(width: 14, height: 2)
                    Text(verbatim: "7-day average").font(.caption2).foregroundStyle(SR.textSecondary)
                }
                HStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 2).fill(SR.sage.opacity(0.25)).frame(width: 12, height: 9)
                    Text(verbatim: "Typical 14–17h").font(.caption2).foregroundStyle(SR.textSecondary)
                }
            }
            Text(
                verbatim:
                    "Today so far: \(dur(SRDay.nightMinutes)) night · \(SRDay.napCount) naps \(dur(SRDay.napMinutes))"
            )
            .font(.caption).foregroundStyle(SR.textSecondary)
        }
    }
}
