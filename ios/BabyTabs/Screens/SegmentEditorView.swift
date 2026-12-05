import SwiftUI

/// The breastfeed edit sheet's segment list (PWA `log/feed/breastfeed/[eventId]`): side, start and
/// end per row, Add segment, and the live summary, or the first rule the rows break instead.
struct SegmentEditor: View {
    let rows: [EditableSegment]
    let error: SegmentValidationError?
    let format: TodayFormat
    let change: ([EditableSegment]) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Segments")
                .font(Theme.Fonts.micro)
                .textCase(.uppercase)
                .foregroundStyle(Theme.Colors.textTertiary)
            ForEach(rows.indices, id: \.self) { index in
                row(index)
            }
            Button("Add segment") { change(BreastfeedSegments.adding(to: rows)) }
                .buttonStyle(TextActionStyle())
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("addSegmentButton")
            if let error {
                Text(verbatim: format.segmentError(error))
                    .font(Theme.Fonts.secondary)
                    .foregroundStyle(Theme.Colors.danger)
                    .accessibilityIdentifier("segmentError")
            } else {
                Text(verbatim: format.segmentSummary(BreastfeedSegments.summarize(rows)))
                    .font(Theme.Fonts.secondary)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .accessibilityIdentifier("segmentSummary")
            }
        }
    }

    private func row(_ index: Int) -> some View {
        let segment = rows[index]
        return VStack(spacing: 10) {
            HStack {
                Picker("Side", selection: Binding(get: { segment.side }, set: { side in edit(index) { $0.side = side } })) {
                    Text(verbatim: format.sideLabel(.left)).tag(BreastSide.left)
                    Text(verbatim: format.sideLabel(.right)).tag(BreastSide.right)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 180)
                .accessibilityIdentifier("segmentSide-\(index)")
                Spacer()
                Button {
                    var next = rows
                    next.remove(at: index)
                    change(next)
                } label: {
                    Image(systemName: "trash").foregroundStyle(Theme.Colors.danger).frame(width: 36, height: 36)
                }
                .accessibilityLabel(Text("Remove segment"))
                .accessibilityIdentifier("removeSegment-\(index)")
            }
            time("Start", segment.startedAt, identifier: "segmentStart-\(index)",
                 suggested: index > 0 ? rows[index - 1].endedAt : segment.endedAt) { value in
                edit(index) { $0.startedAt = value }
            }
            time("End", segment.endedAt, identifier: "segmentEnd-\(index)", suggested: segment.startedAt) { value in
                edit(index) { $0.endedAt = value }
            }
        }
        .padding(14)
        .background(Theme.Colors.surface, in: .rect(cornerRadius: Theme.Radius.field))
    }

    private func edit(_ index: Int, _ apply: (inout EditableSegment) -> Void) {
        var next = rows
        apply(&next[index])
        change(next)
    }

    /// A picked time, or "Set" while the row has none (a new row starts blank, like the PWA's).
    @ViewBuilder
    private func time(_ label: LocalizedStringKey, _ value: Date?, identifier: String, suggested: Date?, set: @escaping (Date) -> Void) -> some View {
        HStack {
            Text(label)
                .font(Theme.Fonts.secondary)
                .foregroundStyle(Theme.Colors.textSecondary)
            Spacer()
            if let value {
                DatePicker(label, selection: Binding(get: { value }, set: { set(EventDraft.minute($0)) }), displayedComponents: [.date, .hourAndMinute])
                    .labelsHidden()
                    .environment(\.timeZone, TimeZone(identifier: AppTimeZone.id)!)
                    .accessibilityIdentifier(identifier)
            } else {
                Button("Set") { set(EventDraft.minute(suggested ?? Date())) }
                    .buttonStyle(TextActionStyle())
                    .accessibilityIdentifier("\(identifier)-set")
            }
        }
    }
}
