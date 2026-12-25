import BabyTabsCore
import SwiftUI

/// Edit breastfeeding's fields: when and how long on top, then "Sides" with one row per side. A tapped
/// row opens its side, start and end under it; the first rule the rows break shows below the list.
struct SegmentEditor: View {
    @Environment(\.palette) private var palette
    let rows: [EditableSegment]
    let error: SegmentValidationError?
    let format: TodayFormat
    let change: ([EditableSegment]) -> Void

    @State private var open: Int?

    /// The Add a side row, which the sheet scrolls to when a side is added.
    static let addRowId = "addSideRow"

    var body: some View {
        let summary = BreastfeedSegments.summarize(rows)
        Section {
            SummaryRow(
                caption: format.feedWindow(summary, now: AppClock.now()),
                value: format.breastfeedLength(summary), detail: format.sideTotals(summary)
            )
            .accessibilityIdentifier("feedSummary")
        }
        Section {
            ForEach(rows.indices, id: \.self) { index in
                sideRow(index)
                if open == index { editor(index) }
            }
            Button("Add a side") {
                open = rows.count
                change(BreastfeedSegments.adding(to: rows))
            }
            .fontWeight(.semibold)
            .foregroundStyle(palette.sage)
            .accessibilityIdentifier("addSideButton")
            .id(Self.addRowId)
        } header: {
            EditSectionTitle("Sides")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if let error {
                    Text(verbatim: format.segmentError(error))
                        .foregroundStyle(palette.danger)
                        .accessibilityIdentifier("sideError")
                }
                Text("Tap a row to change side or time. Swipe to remove it.")
                    .foregroundStyle(palette.textSecondary)
            }
        }
    }

    private func sideRow(_ index: Int) -> some View {
        let side = rows[index]
        let times = format.sideTimes(side)
        return Button {
            open = open == index ? nil : index
        } label: {
            HStack(spacing: 10) {
                Text(verbatim: format.sideLabel(side.side)).foregroundStyle(palette.textPrimary)
                Spacer(minLength: 4)
                Text(verbatim: times.value).fontWeight(.semibold).foregroundStyle(palette.textPrimary)
                Text(verbatim: times.meta ?? "")
                    .font(Theme.Fonts.secondary)
                    .foregroundStyle(palette.textSecondary)
                    .frame(minWidth: 52, alignment: .trailing)
            }
            .monospacedDigit()
            .contentShape(.rect)
        }
        .accessibilityIdentifier("side-\(index)")
        .swipeActions {
            // No destructive role: the list would animate the row away before the rows, which are
            // told apart by position, have changed.
            Button("Remove") { remove(index) }.tint(palette.danger)
        }
    }

    @ViewBuilder
    private func editor(_ index: Int) -> some View {
        let segment = rows[index]
        Picker("Side", selection: Binding(get: { segment.side }, set: { side in edit(index) { $0.side = side } })) {
            Text(verbatim: format.sideLabel(.left)).tag(BreastSide.left)
            Text(verbatim: format.sideLabel(.right)).tag(BreastSide.right)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .accessibilityIdentifier("sidePicker-\(index)")
        time(
            "Start", segment.startedAt, identifier: "sideStart-\(index)",
            suggested: index > 0 ? rows[index - 1].endedAt : segment.endedAt
        ) { value in
            edit(index) { $0.startedAt = value }
        }
        time("End", segment.endedAt, identifier: "sideEnd-\(index)", suggested: segment.startedAt) { value in
            edit(index) { $0.endedAt = value }
        }
    }

    private func remove(_ index: Int) {
        if let current = open { open = current == index ? nil : current > index ? current - 1 : current }
        var next = rows
        next.remove(at: index)
        change(next)
    }

    private func edit(_ index: Int, _ apply: (inout EditableSegment) -> Void) {
        var next = rows
        apply(&next[index])
        change(next)
    }

    /// A picked time, or "Set" while the row has none (a new side starts blank).
    @ViewBuilder
    private func time(
        _ label: LocalizedStringKey, _ value: Date?, identifier: String, suggested: Date?, set: @escaping (Date) -> Void
    ) -> some View {
        if let value {
            TimeField(label: label, value: value, identifier: identifier, change: set)
        } else {
            HStack {
                Text(label)
                Spacer()
                Button("Set") { set(EventDraft.minute(suggested ?? AppClock.now())) }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("\(identifier)-set")
            }
        }
    }
}
