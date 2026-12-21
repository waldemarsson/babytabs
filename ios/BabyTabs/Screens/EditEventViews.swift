import BabyTabsCore
import SwiftUI

// I6: the edit sheet a completed timeline row opens (handoff Round 4 "Edit event"): Cancel, title
// and Save in the toolbar, the kind's fields, Note, and Delete event at the bottom, tinted in the
// event's kind color (SWF-27 D5).

struct EditEventSheet: View {
    @Environment(\.palette) private var palette
    let format: TodayFormat
    /// The baby's night, for the Night sleep switch's automatic call (SWF-114).
    let nightWindow: NightWindow

    @State private var model: EventEditModel
    @State private var confirmingDelete = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(store: TodayStore, draft: EventDraft, format: TodayFormat) {
        self.format = format
        self.nightWindow = store.nightWindow
        _model = State(initialValue: EventEditModel(store: store, draft: draft))
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                GroupedList {
                    // At the top, next to the Save that caused it.
                    if model.error != nil {
                        ErrorText(error: model.error).clearRow()
                    }
                    fields
                    Section("Note") {
                        TextField(text: $model.draft.note) { Text("Note") }
                            .accessibilityIdentifier("noteField")
                    }
                    Section {
                        Button(role: .destructive) {
                            confirmingDelete = true
                        } label: {
                            PendingLabel(
                                title: "Delete event", pending: model.pending == .delete, tint: palette.danger)
                        }
                        .foregroundStyle(palette.danger)
                        .accessibilityIdentifier("deleteEventButton")
                    }
                }
                // GroupedList tints in sage; the edit sheet's controls take the event's kind.
                .tint(palette.tint(kind))
                // A new segment scrolls into view, with Add segment and the summary under it.
                .onChange(of: segmentCount) { old, new in
                    guard new > old else { return }
                    withAnimation(reduceMotion ? nil : .default) {
                        proxy.scrollTo(SegmentEditor.addRowId, anchor: .center)
                    }
                }
            }
            .paletteNavigationTitle(title, inline: true)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("editCancelButton")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await model.save() }
                    } label: {
                        PendingLabel(title: "Save", pending: model.pending == .save, tint: palette.tint(kind))
                    }
                    .disabled(!model.canSave)
                    .accessibilityIdentifier("editSaveButton")
                }
            }
        }
        .tint(palette.tint(kind))
        .disabled(model.pending != nil)
        .interactiveDismissDisabled(model.pending != nil)
        .presentationBackground(palette.bg)
        .onChange(of: model.finished) { _, finished in
            if finished { dismiss() }
        }
        .deleteConfirmation(isPresented: $confirmingDelete) { Task { await model.delete() } }
    }

    private var kind: EventKind {
        switch model.draft.fields {
        case .bottle: .bottle
        case .diaper: .diaper
        case .sleep: .sleep
        case .breastfeed: .breastfeed
        }
    }

    private var segmentCount: Int {
        if case .breastfeed(let rows) = model.draft.fields { rows.count } else { 0 }
    }

    private var title: Text {
        switch model.draft.fields {
        case .bottle: Text("Edit bottle")
        case .diaper: Text("Edit diaper")
        case .sleep: Text("Edit sleep")
        case .breastfeed: Text("Edit breastfeed")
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
            Section {
                TimeField(label: "Start time", value: start, identifier: "editStartPicker") {
                    model.draft.fields = .sleep(start: $0, end: end)
                }
                TimeField(label: "End time", value: end, identifier: "editEndPicker") {
                    model.draft.fields = .sleep(start: start, end: $0)
                }
                NightSleepToggle(
                    isOn: Binding(
                        get: {
                            NightSleepRule.effectiveKind(
                                start: start, end: end, kind: model.draft.sleepKind, window: nightWindow) == .night
                        },
                        set: { model.draft.sleepKind = $0 ? .night : .nap }
                    ))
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

/// The bottle log sheet's presets, selected in bottle amber, and the custom amount.
private struct BottleFields: View {
    @Environment(\.palette) private var palette
    let preset: Int?
    let customOpen: Bool
    let customText: String
    let change: (Int?, Bool, String) -> Void

    @FocusState private var customFocused: Bool

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
            ForEach(BottleRules.presets, id: \.self) { amount in
                let selected = preset == amount && !customOpen
                Button {
                    change(amount, false, "")
                } label: {
                    Text("\(amount) ml")
                        .font(Theme.Fonts.cardTitle)
                        .foregroundStyle(selected ? palette.bg : palette.textPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 18)
                        .background(
                            selected ? palette.tint(.bottle) : palette.surface,
                            in: .rect(cornerRadius: Theme.Radius.card)
                        )
                        .contentShape(.rect)
                }
                // Borderless: each preset takes its own tap, not the whole row.
                .buttonStyle(.borderless)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("preset-\(amount)")
            }
        }
        .clearRow(edgeToEdge: true)
        Section {
            if customOpen {
                TextField(
                    text: Binding(get: { customText }, set: { change(nil, true, BottleRules.sanitize($0)) }),
                    prompt: Text("Amount (ml)")
                ) { Text("Amount (ml)") }
                .keyboardType(.numberPad)
                .focused($customFocused)
                .accessibilityIdentifier("customAmountField")
            } else {
                Button("Custom amount") {
                    change(nil, true, "")
                    customFocused = true
                }
                .accessibilityIdentifier("customAmountButton")
            }
        }
    }
}

/// The diaper sheet's seven options; the selected one in the diaper color.
private struct DiaperFields: View {
    @Environment(\.palette) private var palette
    let selected: DiaperOption
    let format: TodayFormat
    let change: (DiaperOption) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
            ForEach(DiaperOption.all, id: \.self) { option in
                let isSelected = option == selected
                Button {
                    change(option)
                } label: {
                    VStack(spacing: 10) {
                        DiaperGlyph(type: option.type).frame(width: 26, height: 26)
                        Text(verbatim: format.diaperType(option.type, size: option.size))
                            .font(Theme.Fonts.body)
                            .foregroundStyle(palette.textPrimary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(
                        isSelected ? palette.badge(.diaper) : palette.surface,
                        in: .rect(cornerRadius: Theme.Radius.card)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(
                            isSelected ? palette.tint(.diaper) : .clear, lineWidth: 1.5)
                    )
                    .contentShape(.rect)
                }
                .buttonStyle(.borderless)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("diaper-\(option.type.rawValue)-\(option.size?.rawValue ?? "none")")
            }
        }
        .clearRow(edgeToEdge: true)
    }
}

/// A Stockholm date and time row, picked to the minute. No bounds: the server's rules answer (D4).
struct TimeField: View {
    let label: LocalizedStringKey
    let value: Date
    let identifier: String
    let change: (Date) -> Void

    var body: some View {
        DatePicker(
            label,
            selection: Binding(get: { value }, set: { change(EventDraft.minute($0)) }),
            displayedComponents: [.date, .hourAndMinute]
        )
        .environment(\.timeZone, AppTimeZone.current)
        .accessibilityIdentifier(identifier)
    }
}
