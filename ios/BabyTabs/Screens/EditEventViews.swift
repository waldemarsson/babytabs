import SwiftUI

// I6: the edit sheet a completed timeline row opens (handoff Round 4 "Edit event"): Cancel, title
// and Save in the header, the kind's fields, Note, and Delete event at the bottom.

extension EventDraft: Identifiable {
    var id: String { original.id }
}

struct EditEventSheet: View {
    let format: TodayFormat

    @State private var model: EventEditModel
    @State private var confirmingDelete = false
    @Environment(\.dismiss) private var dismiss

    init(store: TodayStore, draft: EventDraft, format: TodayFormat) {
        self.format = format
        _model = State(initialValue: EventEditModel(store: store, draft: draft))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    fields
                    FormField(label: "Note") {
                        TextField(text: $model.draft.note) { Text(verbatim: "") }
                            .accessibilityIdentifier("noteField")
                    }
                    ErrorText(error: model.error)
                    Button { confirmingDelete = true } label: {
                        PendingLabel(title: "Delete event", pending: model.pending == .delete)
                    }
                    .buttonStyle(DangerButtonStyle())
                    .padding(.top, 8)
                    .accessibilityIdentifier("deleteEventButton")
                }
                .padding(.horizontal, 22)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .disabled(model.pending != nil)
        .background(Theme.Colors.bg)
        .interactiveDismissDisabled(model.pending != nil)
        .onChange(of: model.finished) { _, finished in
            if finished { dismiss() }
        }
        .deleteConfirmation(isPresented: $confirmingDelete) { Task { await model.delete() } }
        .accessibilityIdentifier("editSheet")
    }

    private var header: some View {
        HStack {
            Button("Cancel") { dismiss() }
                .buttonStyle(TextActionStyle(muted: true))
                .accessibilityIdentifier("editCancelButton")
            Spacer()
            Text(title)
                .font(Theme.Fonts.cardTitle)
                .foregroundStyle(Theme.Colors.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button { Task { await model.save() } } label: {
                Text("Save").opacity(model.pending == .save ? 0 : 1)
                    .overlay { if model.pending == .save { ProgressView().tint(Theme.Colors.sage) } }
            }
            .buttonStyle(TextActionStyle())
            .disabled(!model.canSave)
            .accessibilityIdentifier("editSaveButton")
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
    }

    private var title: LocalizedStringKey {
        switch model.draft.fields {
        case .bottle: "Edit bottle"
        case .diaper: "Edit diaper"
        case .sleep: "Edit sleep"
        case .breastfeed: "Edit breastfeed"
        }
    }

    @ViewBuilder
    private var fields: some View {
        switch model.draft.fields {
        case .bottle(let preset, let customOpen, let customText):
            BottleFields(preset: preset, customOpen: customOpen, customText: customText) {
                model.draft.fields = .bottle(preset: $0, customOpen: $1, customText: $2)
            }
        case .diaper(let selected):
            DiaperFields(selected: selected, format: format) { model.draft.fields = .diaper($0) }
        case .sleep(let start, let end):
            TimeField(label: "Start time", value: start, identifier: "editStartPicker") {
                model.draft.fields = .sleep(start: $0, end: end)
            }
            TimeField(label: "End time", value: end, identifier: "editEndPicker") {
                model.draft.fields = .sleep(start: start, end: $0)
            }
        case .breastfeed(let rows):
            SegmentEditor(rows: rows, error: model.draft.segmentError, format: format) {
                model.draft.fields = .breastfeed($0)
            }
        }
    }
}

extension View {
    /// "Delete this event?" with Delete and Cancel (PWA `confirmDeletePrompt`).
    func deleteConfirmation(isPresented: Binding<Bool>, delete: @escaping () -> Void) -> some View {
        alert("Delete this event?", isPresented: isPresented) {
            Button("Delete", role: .destructive, action: delete)
                .accessibilityIdentifier("confirmDeleteButton")
            Button("Cancel", role: .cancel) {}
        }
    }
}

/// The bottle log screen's presets and custom amount.
private struct BottleFields: View {
    let preset: Int?
    let customOpen: Bool
    let customText: String
    let change: (Int?, Bool, String) -> Void

    @FocusState private var customFocused: Bool

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
            ForEach(BottleRules.presets, id: \.self) { amount in
                let selected = preset == amount && !customOpen
                Button { change(amount, false, "") } label: {
                    Text("\(amount) ml")
                        .font(Theme.Fonts.cardTitle)
                        .foregroundStyle(selected ? Theme.Colors.peachTextOn : Theme.Colors.textPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 22)
                        .background(selected ? Theme.Colors.peach : Theme.Colors.surface, in: .rect(cornerRadius: 22))
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("preset-\(amount)")
            }
        }
        if customOpen {
            FormField(label: "Amount (ml)") {
                TextField(text: Binding(get: { customText }, set: { change(nil, true, BottleRules.sanitize($0)) })) { Text(verbatim: "") }
                    .keyboardType(.numberPad)
                    .focused($customFocused)
                    .accessibilityIdentifier("customAmountField")
            }
        } else {
            Button("Custom amount") {
                change(nil, true, "")
                customFocused = true
            }
            .buttonStyle(TextActionStyle())
            .frame(maxWidth: .infinity)
            .accessibilityIdentifier("customAmountButton")
        }
    }
}

/// The diaper screen's seven options; the selected one is highlighted.
private struct DiaperFields: View {
    let selected: DiaperOption
    let format: TodayFormat
    let change: (DiaperOption) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
            ForEach(DiaperOption.all, id: \.self) { option in
                let isSelected = option == selected
                Button { change(option) } label: {
                    VStack(spacing: 10) {
                        DiaperGlyph(type: option.type).frame(width: 26, height: 26)
                        Text(verbatim: format.diaperType(option.type, size: option.size))
                            .font(Theme.Fonts.body)
                            .foregroundStyle(Theme.Colors.textPrimary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
                    .background(isSelected ? Theme.Colors.sageTintBg : Theme.Colors.surface, in: .rect(cornerRadius: 22))
                    .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(isSelected ? Theme.Colors.sage : .clear, lineWidth: 1.5))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("diaper-\(option.type.rawValue)-\(option.size?.rawValue ?? "none")")
            }
        }
    }
}

/// A Stockholm date and time, picked to the minute. No bounds: the server's rules answer (D4).
struct TimeField: View {
    let label: LocalizedStringKey
    let value: Date
    let identifier: String
    let change: (Date) -> Void

    var body: some View {
        HStack {
            Text(label)
                .font(Theme.Fonts.secondary)
                .foregroundStyle(Theme.Colors.textSecondary)
            Spacer()
            DatePicker(
                label,
                selection: Binding(get: { value }, set: { change(EventDraft.minute($0)) }),
                displayedComponents: [.date, .hourAndMinute]
            )
            .labelsHidden()
            .environment(\.timeZone, TimeZone(identifier: AppTimeZone.id)!)
            .accessibilityIdentifier(identifier)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Theme.Colors.surface, in: .rect(cornerRadius: Theme.Radius.field))
    }
}
