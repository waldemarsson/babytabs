import BabyTabsCore
import SwiftUI

/// The breastfeed edit sheet's segment list (PWA `log/feed/breastfeed/[eventId]`): side, start and
/// end per row, Add segment, and the live summary, or the first rule the rows break instead.
struct SegmentEditor: View {
    @Environment(\.palette) private var palette
    let rows: [EditableSegment]
    let error: SegmentValidationError?
    let format: TodayFormat
    let change: ([EditableSegment]) -> Void

    /// The Add segment row, which the sheet scrolls to when a segment is added.
    static let addRowId = "addSegmentRow"

    var body: some View {
        ForEach(rows.indices, id: \.self) { index in
            Section("Segment \(index + 1)") { row(index) }
        }
        Section {
            Button {
                change(BreastfeedSegments.adding(to: rows))
            } label: {
                Label("Add segment", systemImage: "plus")
            }
            .accessibilityIdentifier("addSegmentButton")
            .id(Self.addRowId)
        } footer: {
            if let error {
                Text(verbatim: format.segmentError(error))
                    .foregroundStyle(palette.danger)
                    .accessibilityIdentifier("segmentError")
            } else {
                Text(verbatim: format.segmentSummary(BreastfeedSegments.summarize(rows)))
                    .accessibilityIdentifier("segmentSummary")
            }
        }
    }

    @ViewBuilder
    private func row(_ index: Int) -> some View {
        let segment = rows[index]
        Picker("Side", selection: Binding(get: { segment.side }, set: { side in edit(index) { $0.side = side } })) {
            Text(verbatim: format.sideLabel(.left)).tag(BreastSide.left)
            Text(verbatim: format.sideLabel(.right)).tag(BreastSide.right)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .accessibilityIdentifier("segmentSide-\(index)")
        time(
            "Start", segment.startedAt, identifier: "segmentStart-\(index)",
            suggested: index > 0 ? rows[index - 1].endedAt : segment.endedAt
        ) { value in
            edit(index) { $0.startedAt = value }
        }
        time("End", segment.endedAt, identifier: "segmentEnd-\(index)", suggested: segment.startedAt) { value in
            edit(index) { $0.endedAt = value }
        }
        Button("Remove segment", role: .destructive) {
            var next = rows
            next.remove(at: index)
            change(next)
        }
        .foregroundStyle(palette.danger)
        .accessibilityIdentifier("removeSegment-\(index)")
    }

    private func edit(_ index: Int, _ apply: (inout EditableSegment) -> Void) {
        var next = rows
        apply(&next[index])
        change(next)
    }

    /// A picked time, or "Set" while the row has none (a new row starts blank, like the PWA's).
    @ViewBuilder
    private func time(
        _ label: LocalizedStringKey, _ value: Date?, identifier: String, suggested: Date?, set: @escaping (Date) -> Void
    ) -> some View {
        if let value {
            DatePicker(
                label, selection: Binding(get: { value }, set: { set(EventDraft.minute($0)) }),
                displayedComponents: [.date, .hourAndMinute]
            )
            .environment(\.timeZone, AppTimeZone.current)
            .accessibilityIdentifier(identifier)
        } else {
            HStack {
                Text(label)
                Spacer()
                Button("Set") { set(EventDraft.minute(suggested ?? Date())) }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("\(identifier)-set")
            }
        }
    }
}
