import BabyTabsCore
import SwiftUI

// I6: the edit sheet a completed timeline row opens: Cancel, title and Save in the toolbar, the time
// first, then the kind's fields, Note and Delete (SWF-172).

struct EditEventSheet: View {
    @Environment(\.palette) private var palette
    let format: TodayFormat
    /// The baby's night, for the Night sleep switch's automatic call (SWF-114).
    let nightWindow: NightWindow
    private let birthDate: String

    @State private var model: EventEditModel
    @State private var confirmingDelete = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(store: TodayStore, draft: EventDraft, format: TodayFormat) {
        self.format = format
        self.nightWindow = store.nightWindow
        self.birthDate = store.selectedBaby?.birthDate ?? ""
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
                    NoteSection(note: $model.draft.note, identifier: "noteField")
                    Section {
                        Button(role: .destructive) {
                            confirmingDelete = true
                        } label: {
                            PendingLabel(title: "Delete", pending: model.pending == .delete, tint: palette.danger)
                                .fontWeight(.semibold)
                                .frame(maxWidth: .infinity)
                        }
                        .foregroundStyle(palette.danger)
                        .accessibilityIdentifier("deleteEventButton")
                    }
                }
                .listSectionSpacing(.compact)
                // A new side scrolls into view, with Add a side under it.
                .onChange(of: sideCount) { old, new in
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
                        PendingLabel(title: "Save", pending: model.pending == .save, tint: palette.sage)
                    }
                    .disabled(!model.canSave)
                    .accessibilityIdentifier("editSaveButton")
                }
            }
        }
        .tint(palette.sage)
        .disabled(model.pending != nil)
        .interactiveDismissDisabled(model.pending != nil)
        .presentationBackground(palette.bg)
        .onChange(of: model.finished) { _, finished in
            if finished { dismiss() }
        }
        .deleteConfirmation(isPresented: $confirmingDelete) { Task { await model.delete() } }
    }

    private var sideCount: Int {
        if case .breastfeed(let rows) = model.draft.fields { rows.count } else { 0 }
    }

    private var title: Text {
        switch model.draft.fields {
        case .bottle: Text("Bottle")
        case .diaper: Text("Diaper")
        case .solids: Text("Solids")
        case .sleep: Text("Sleep")
        // "Breastfeeding" is the running feed's "Ammar" in Swedish.
        case .breastfeed: Text("Breastfeeding (Charts)")
        }
    }

    @ViewBuilder
    private var fields: some View {
        switch model.draft.fields {
        case .bottle(let preset, let customOpen, let customText):
            timeSection
            BottleFields(preset: preset, customOpen: customOpen, customText: customText) {
                model.draft.fields = .bottle(preset: $0, customOpen: $1, customText: $2)
            }
        case .diaper(let selected):
            timeSection
            DiaperOptions(selected: selected, format: format) { model.draft.fields = .diaper($0) }
                .clearRow(edgeToEdge: true)
        case .solids(let selected):
            timeSection
            SolidsSizes(selected: selected, format: format) { model.draft.fields = .solids($0) }
                .clearRow(edgeToEdge: true)
        case .sleep(let start, let end):
            SleepFields(
                start: start, end: end, kind: model.draft.sleepKind, nightWindow: nightWindow, format: format,
                identifiers: ("editStartPicker", "editEndPicker"),
                setTimes: { model.draft.fields = .sleep(start: $0, end: $1) },
                setKind: { model.draft.sleepKind = $0 })
        case .breastfeed(let rows):
            SegmentEditor(rows: rows, error: model.draft.segmentError, format: format) {
                model.draft.fields = .breastfeed($0)
            }
        }
    }

    private var timeSection: some View {
        Section {
            TimeField(
                label: "Time", value: model.draft.time, identifier: "editTimePicker",
                range: InstantRules.pickable(
                    birthDate: birthDate, now: AppClock.now(), including: model.draft.original.startTime)
            ) {
                model.draft.time = $0
            }
        }
    }
}

/// Edit sleep and Log past sleep: the kind and length on top, which follow the times and the switch
/// under them.
struct SleepFields: View {
    let start: Date
    let end: Date
    /// The parent's night/nap call; `nil` = automatic.
    let kind: SleepKind?
    let nightWindow: NightWindow
    let format: TodayFormat
    let identifiers: (start: String, end: String)
    let setTimes: (Date, Date) -> Void
    let setKind: (SleepKind) -> Void

    var body: some View {
        let summary = format.sleepSummary(startedAt: start, endedAt: end, kind: kind, nightWindow: nightWindow)
        Section {
            SummaryRow(caption: summary.meta, value: summary.value)
                .accessibilityIdentifier("sleepSummary")
        }
        Section {
            TimeField(label: "Fell asleep", value: start, identifier: identifiers.start) { setTimes($0, end) }
            TimeField(label: "Woke up", value: end, identifier: identifiers.end) { setTimes(start, $0) }
            NightSleepToggle(
                isOn: Binding(
                    get: {
                        NightSleepRule.effectiveKind(start: start, end: end, kind: kind, window: nightWindow) == .night
                    },
                    set: { setKind($0 ? .night : .nap) }
                ))
        }
    }
}

/// The note as one row: its name, and the text or "Add" on the right.
struct NoteSection: View {
    @Binding var note: String
    let identifier: String

    var body: some View {
        Section {
            NoteRow(note: $note, identifier: identifier)
        }
    }
}

struct NoteRow: View {
    @Environment(\.palette) private var palette
    @Binding var note: String
    let identifier: String

    var body: some View {
        HStack(spacing: 16) {
            Text("Note").accessibilityHidden(true)
            TextField(text: $note, prompt: Text("Add").foregroundStyle(palette.textSecondary)) { Text("Note") }
                .multilineTextAlignment(.trailing)
                .accessibilityIdentifier(identifier)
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
    let preset: Int?
    let customOpen: Bool
    let customText: String
    let change: (Int?, Bool, String) -> Void

    @FocusState private var customFocused: Bool

    var body: some View {
        Section {
            VStack(spacing: 8) {
                BottlePresets(selected: customOpen ? nil : preset) { change($0, false, "") }
                if !customOpen {
                    OtherAmountButton {
                        change(nil, true, "")
                        customFocused = true
                    }
                }
            }
            .clearRow(edgeToEdge: true)
        } header: {
            EditSectionTitle("Amount")
        }
        if customOpen {
            Section {
                TextField(
                    text: Binding(get: { customText }, set: { change(nil, true, BottleRules.sanitize($0)) }),
                    prompt: Text("Amount (ml)")
                ) { Text("Amount (ml)") }
                .keyboardType(.numberPad)
                .focused($customFocused)
                .accessibilityIdentifier("customAmountField")
            }
        }
    }
}

/// Under the presets, across their width: opens the number field.
struct OtherAmountButton: View {
    @Environment(\.palette) private var palette
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("Other amount")
                .font(Theme.Fonts.cardTitle)
                .foregroundStyle(palette.textPrimary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(palette.surface, in: .rect(cornerRadius: Theme.Radius.card))
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .accessibilityIdentifier("customAmountButton")
    }
}

/// The preset amounts in one row, the selected one in bottle amber: Log feed and Edit bottle.
struct BottlePresets: View {
    @Environment(\.palette) private var palette
    let selected: Int?
    let select: (Int) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(BottleRules.presets, id: \.self) { amount in
                let isSelected = amount == selected
                Button {
                    select(amount)
                } label: {
                    Text("\(amount) ml")
                        .font(Theme.Fonts.cardTitle)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(isSelected ? palette.bg : palette.textPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 18)
                        .background(
                            isSelected ? palette.tint(.bottle) : palette.surface,
                            in: .rect(cornerRadius: Theme.Radius.card)
                        )
                        .contentShape(.rect)
                }
                // Borderless: in a list each preset takes its own tap, not the whole row.
                .buttonStyle(.borderless)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("preset-\(amount)")
            }
        }
    }
}

/// The three solids sizes in one row, the selected one in the solids color: Log feed and Edit solids.
struct SolidsSizes: View {
    @Environment(\.palette) private var palette
    let selected: SolidsSize?
    let format: TodayFormat
    let select: (SolidsSize) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(SolidsSize.allCases, id: \.self) { size in
                let isSelected = size == selected
                Button {
                    select(size)
                } label: {
                    Text(verbatim: format.solidsSize(size))
                        .font(Theme.Fonts.cardTitle)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(isSelected ? palette.bg : palette.textPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 18)
                        .background(
                            isSelected ? palette.tint(.solids) : palette.surface,
                            in: .rect(cornerRadius: Theme.Radius.card)
                        )
                        .contentShape(.rect)
                }
                // Borderless: in a list each size takes its own tap, not the whole row.
                .buttonStyle(.borderless)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("solids-\(size.rawValue)")
            }
        }
    }
}

/// A section title in the edit sheets: "Amount", "Sides".
struct EditSectionTitle: View {
    @Environment(\.palette) private var palette
    let title: LocalizedStringKey

    init(_ title: LocalizedStringKey) { self.title = title }

    var body: some View {
        Text(title).font(Theme.Fonts.cardTitle).foregroundStyle(palette.textPrimary)
    }
}

/// The seven options, small beside large and Dry across the full width; the selected one in the diaper color:
/// Log diaper and Edit diaper.
struct DiaperOptions: View {
    @Environment(\.palette) private var palette
    let selected: DiaperOption?
    let format: TodayFormat
    let select: (DiaperOption) -> Void

    var body: some View {
        let sized = DiaperOption.all.filter { $0.type != .empty }
        VStack(spacing: 8) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                ForEach(sized, id: \.self) { button($0) }
            }
            button(DiaperOption(type: .empty))
        }
    }

    private func button(_ option: DiaperOption) -> some View {
        let isSelected = option == selected
        return Button {
            select(option)
        } label: {
            HStack(spacing: 8) {
                DiaperGlyph(type: option.type)
                    .frame(width: 24, height: 24)
                    // The dots keep their own dark ground on the filled option.
                    .background(isSelected ? palette.bg : .clear, in: .circle)
                Text(verbatim: format.diaperType(option.type, size: option.size))
                    .font(Theme.Fonts.cardTitle)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .foregroundStyle(isSelected ? palette.bg : palette.textPrimary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
            .background(
                isSelected ? palette.tint(.diaper) : palette.surface, in: .rect(cornerRadius: Theme.Radius.card)
            )
            .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("diaper-\(option.type.rawValue)-\(option.size?.rawValue ?? "none")")
    }
}

/// A date and time row in the app's zone, picked to the minute. No bounds by default: the store's rules
/// answer (D4). Bottles, diapers and solids pass the ones their picker stops at.
struct TimeField: View {
    let label: LocalizedStringKey
    let value: Date
    let identifier: String
    var range: ClosedRange<Date> = .distantPast ... .distantFuture
    let change: (Date) -> Void

    var body: some View {
        DatePicker(
            label,
            // On the minute both ways: a value with seconds would come back changed from the first
            // turn, and moving the wheel to it stops the turn short.
            selection: Binding(get: { EventDraft.minute(value) }, set: { change(EventDraft.minute($0)) }),
            in: range,
            displayedComponents: [.date, .hourAndMinute]
        )
        .appTimePicker()
        .accessibilityIdentifier(identifier)
    }
}
