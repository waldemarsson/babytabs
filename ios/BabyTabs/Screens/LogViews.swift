import SwiftUI

// The quick-action screens Today opens (PWA `routes/log/{sleep,feed,feed/bottle,diaper}`). Each
// writes for the baby Today shows and ends on a Saved confirmation that returns to Today.

/// PWA `SavedConfirmation.svelte`: back to Today (or where the caller says) after a second, or on
/// the link.
struct SavedConfirmationView: View {
    let title: LocalizedStringKey
    let subtitle: String
    let tint: Color
    var backLabel: LocalizedStringKey = "Back to Today"
    let backToToday: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "checkmark")
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(tint)
                .frame(width: 72, height: 72)
                .background(tint.opacity(0.18), in: .circle)
            VStack(spacing: 6) {
                Text(title)
                    .font(Theme.Fonts.screenTitle)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .accessibilityIdentifier("savedTitle")
                Text(verbatim: subtitle)
                    .font(Theme.Fonts.secondary)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .accessibilityIdentifier("savedSubtitle")
            }
            Button(backLabel, action: backToToday)
                .buttonStyle(TextActionStyle())
                .accessibilityIdentifier("backToTodayButton")
            Spacer()
        }
        .multilineTextAlignment(.center)
        .screenLayout()
        .navigationBarBackButtonHidden()
        .task {
            // Leaving the screen cancels this, so "Back to Today" first never returns twice.
            try? await Task.sleep(for: Self.autoReturn)
            if !Task.isCancelled { backToToday() }
        }
    }

    private static var autoReturn: Duration {
        #if DEBUG
        // UI tests hold the confirmation to read it: `-babytabs-saved-delay 4`.
        let seconds = UserDefaults.standard.double(forKey: "babytabs-saved-delay")
        if seconds > 0 { return .seconds(seconds) }
        #endif
        return .seconds(1)
    }
}

// MARK: Sleep

/// Opened from the sleep hero and the running timeline row.
struct RunningSleepView: View {
    let store: TodayStore
    let format: TodayFormat
    let backToToday: () -> Void

    @State private var model: RunningSleepModel
    @State private var now = Date()

    init(store: TodayStore, format: TodayFormat, backToToday: @escaping () -> Void) {
        self.store = store
        self.format = format
        self.backToToday = backToToday
        _model = State(initialValue: RunningSleepModel(store: store))
    }

    var body: some View {
        Group {
            switch model.phase {
            case .loading:
                ProgressView().tint(Theme.Colors.sage).frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.Colors.bg)
            case .running(_, let startedAt):
                running(startedAt)
            case .saved(let saved):
                SavedConfirmationView(
                    title: "Nap logged",
                    subtitle: format.savedSleep(minutes: saved.minutes, startedAt: saved.startedAt, endedAt: saved.endedAt),
                    tint: Theme.Colors.sage,
                    backToToday: backToToday
                )
            case .gone:
                Theme.Colors.bg.onAppear(perform: backToToday)
            }
        }
        .task { await model.load() }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                now = Date()
            }
        }
    }

    private func running(_ startedAt: Date) -> some View {
        VStack(spacing: 16) {
            ScreenHeader(title: "\(store.selectedBaby?.name ?? "") is sleeping")
            Spacer()
            Image(systemName: "moon.zzz")
                .font(.system(size: 28))
                .foregroundStyle(Theme.Colors.sage)
                .frame(width: 64, height: 64)
                .background(Theme.Colors.sage.opacity(0.22), in: .circle)
                .padding(16)
                .background(Theme.Colors.sage.opacity(0.14), in: .circle)
            Text(verbatim: format.sleepingSubtitle(startedAt, now: now))
                .font(Theme.Fonts.secondary)
                .foregroundStyle(Theme.Colors.textSecondary)
                .accessibilityIdentifier("sleepStartedAgo")
            if model.editingStart == nil {
                Button("Change start time") { model.openEditor() }
                    .buttonStyle(TextActionStyle())
                    .disabled(model.pending || !store.isOnline)
                    .accessibilityIdentifier("changeStartButton")
            } else {
                startEditor
            }
            Spacer()
            ErrorText(error: model.error)
            Button { Task { await model.stop() } } label: {
                PendingLabel(title: "Stop sleep", pending: model.pending && model.editingStart == nil)
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(model.pending || model.editingStart != nil || !store.isOnline)
            .accessibilityIdentifier("stopSleepButton")
        }
        .screenLayout()
    }

    private var startEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Start time")
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
            DatePicker(
                "Start time",
                selection: Binding(get: { model.editingStart ?? now }, set: { model.editingStart = $0 }),
                in: ...RunningSleepModel.latestPickableStart(now: now),
                displayedComponents: [.date, .hourAndMinute]
            )
            .datePickerStyle(.wheel)
            .labelsHidden()
            .frame(maxWidth: .infinity)
            // Clock times are Stockholm's everywhere in the app.
            .environment(\.timeZone, TimeZone(identifier: AppTimeZone.id)!)
            .disabled(model.pending)
            .accessibilityIdentifier("startTimePicker")
            HStack(spacing: 16) {
                Spacer()
                Button("Cancel") { model.cancelEditor() }
                    .buttonStyle(TextActionStyle(muted: true))
                    .disabled(model.pending)
                    .accessibilityIdentifier("cancelStartButton")
                Button { Task { await model.saveStart() } } label: { Text("Save") }
                    .buttonStyle(TextActionStyle())
                    .disabled(model.pending || !store.isOnline)
                    .accessibilityIdentifier("saveStartButton")
            }
        }
    }
}

// MARK: Feed

/// The breastfeed start buttons above Bottle. Opened while a session runs, it goes to that session
/// (PWA `log/feed/+page.svelte`).
struct FeedView: View {
    let store: TodayStore
    let format: TodayFormat
    let openRunning: () -> Void

    @State private var model: BreastStartModel

    init(store: TodayStore, format: TodayFormat, openRunning: @escaping () -> Void) {
        self.store = store
        self.format = format
        self.openRunning = openRunning
        _model = State(initialValue: BreastStartModel(store: store))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ScreenHeader(title: "Log feed", subtitle: Text("\(store.selectedBaby?.name ?? "") · now"))
            if model.loaded {
                BreastStartButtons(model: model, format: format, online: store.isOnline)
            } else {
                ProgressView().tint(Theme.Colors.sage).frame(maxWidth: .infinity).padding(.vertical, 24)
            }
            ErrorText(error: model.error)
            NavigationLink(value: TodayDestination.bottle) {
                HStack(spacing: 14) {
                    Image(systemName: EventKind.bottle.symbol)
                        .font(.system(size: 24))
                        .foregroundStyle(Theme.Colors.peach)
                        .frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Bottle")
                            .font(Theme.Fonts.cardTitle)
                            .foregroundStyle(Theme.Colors.textPrimary)
                        Text("Log an amount in ml")
                            .font(Theme.Fonts.secondary)
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").foregroundStyle(Theme.Colors.textSecondary)
                }
                .padding(18)
                .background(Theme.Colors.surface, in: .rect(cornerRadius: 22))
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("bottleOption")
            Spacer()
        }
        .screenLayout()
        .task { await model.load() }
        .onChange(of: model.opensRunning) { _, opens in
            if opens { openRunning() }
        }
    }
}

struct BottleView: View {
    let store: TodayStore
    let format: TodayFormat
    let backToToday: () -> Void

    @State private var preset: Int?
    @State private var customOpen = false
    @State private var customText = ""
    @State private var save = SaveModel<Int>()
    @FocusState private var customFocused: Bool

    private var amount: Int? { BottleRules.amount(preset: preset, customOpen: customOpen, customText: customText) }

    var body: some View {
        if let saved = save.saved {
            SavedConfirmationView(title: "Bottle logged", subtitle: format.savedBottle(saved), tint: Theme.Colors.peach, backToToday: backToToday)
        } else {
            form
        }
    }

    private var form: some View {
        VStack(spacing: 16) {
            ScreenHeader(title: "Log bottle", subtitle: Text("\(store.selectedBaby?.name ?? "") · now"))
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                ForEach(BottleRules.presets, id: \.self) { amount in
                    let selected = preset == amount && !customOpen
                    Button {
                        preset = amount
                        customOpen = false
                        customText = ""
                    } label: {
                        Text("\(amount) ml")
                            .font(Theme.Fonts.cardTitle)
                            .foregroundStyle(selected ? Theme.Colors.peachTextOn : Theme.Colors.textPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 26)
                            .background(selected ? Theme.Colors.peach : Theme.Colors.surface, in: .rect(cornerRadius: 22))
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .disabled(save.pending)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("preset-\(amount)")
                }
            }
            if customOpen {
                FormField(label: "Amount (ml)") {
                    TextField(text: $customText) { Text(verbatim: "") }
                        .keyboardType(.numberPad)
                        .focused($customFocused)
                        .disabled(save.pending)
                        .onChange(of: customText) { _, text in
                            let clean = BottleRules.sanitize(text)
                            if clean != text { customText = clean }
                        }
                        .accessibilityIdentifier("customAmountField")
                }
            } else {
                Button("Custom amount") {
                    customOpen = true
                    preset = nil
                    customFocused = true
                }
                .buttonStyle(TextActionStyle())
                .disabled(save.pending)
                .accessibilityIdentifier("customAmountButton")
            }
            ErrorText(error: save.error)
            Spacer()
            Button {
                guard let amount else { return }
                Task {
                    await save.save(store) { session, baby throws(FlowError) in
                        _ = try await session.logBottle(babyId: baby, amountMl: amount)
                        return amount
                    }
                }
            } label: { PendingLabel(title: "Save", pending: save.pending) }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(amount == nil || save.pending)
                .accessibilityIdentifier("saveButton")
        }
        .screenLayout()
    }
}

// MARK: Diaper

/// One tap on an option saves it, with the note when its field is open.
struct DiaperView: View {
    let store: TodayStore
    let format: TodayFormat
    let backToToday: () -> Void

    @State private var noteOpen = false
    @State private var note = ""
    @State private var saving: DiaperOption?
    @State private var save = SaveModel<DiaperOption>()

    var body: some View {
        if let saved = save.saved {
            SavedConfirmationView(title: "Diaper logged", subtitle: format.savedDiaper(saved), tint: Theme.Colors.sage, backToToday: backToToday)
        } else {
            form
        }
    }

    private var form: some View {
        ScrollView {
            VStack(spacing: 16) {
                ScreenHeader(title: "Log diaper", subtitle: Text("\(store.selectedBaby?.name ?? "") · now"))
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                    ForEach(DiaperOption.all, id: \.self) { option in
                        Button { log(option) } label: { tile(option) }
                            .buttonStyle(.plain)
                            .disabled(save.pending)
                            .accessibilityIdentifier("diaper-\(option.type.rawValue)-\(option.size?.rawValue ?? "none")")
                    }
                }
                ErrorText(error: save.error)
                if noteOpen {
                    FormField(label: "Note") {
                        TextField(text: $note) { Text(verbatim: "") }
                            .disabled(save.pending)
                            .accessibilityIdentifier("noteField")
                    }
                } else {
                    Button("Add note") { noteOpen = true }
                        .buttonStyle(TextActionStyle())
                        .accessibilityIdentifier("addNoteButton")
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 24)
            .padding(.bottom, 32)
        }
        .background(Theme.Colors.bg)
    }

    private func log(_ option: DiaperOption) {
        let notes = DiaperRules.note(note, open: noteOpen)
        saving = option
        Task {
            await save.save(store) { session, baby throws(FlowError) in
                _ = try await session.logDiaper(babyId: baby, option, notes: notes)
                return option
            }
            saving = nil
        }
    }

    private func tile(_ option: DiaperOption) -> some View {
        VStack(spacing: 10) {
            Group {
                if saving == option {
                    ProgressView().tint(Theme.Colors.sage)
                } else {
                    DiaperGlyph(type: option.type)
                }
            }
            .frame(width: 26, height: 26)
            Text(verbatim: format.diaperType(option.type, size: option.size))
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.Colors.textPrimary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
        .background(Theme.Colors.surface, in: .rect(cornerRadius: 22))
        .opacity(save.pending ? 0.6 : 1)
        .contentShape(.rect)
    }
}

/// A diaper option's dot, on the log and edit screens.
struct DiaperGlyph: View {
    let type: DiaperType

    var body: some View {
        switch type {
        case .pee: Circle().fill(Theme.Colors.diaperPee).padding(3)
        case .poop: Circle().fill(Theme.Colors.diaperPoop).padding(3)
        case .both:
            ZStack {
                Circle().fill(Theme.Colors.diaperPee).frame(width: 16).offset(x: -3)
                Circle().fill(Theme.Colors.diaperPoop.opacity(0.9)).frame(width: 16).offset(x: 3)
            }
        case .empty: Circle().strokeBorder(Theme.Colors.textDisabled, lineWidth: 2).padding(3)
        }
    }
}
