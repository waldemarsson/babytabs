import BabyTabsCore
import SwiftUI

// The log sheets and running drawers Today presents (PWA `routes/log/{sleep,feed,feed/bottle,diaper}`).
// Each writes for the baby Today shows and ends on a Saved confirmation that closes the sheet.

/// PWA `SavedConfirmation.svelte`: back to Today (or where the caller says) after a second, or on
/// the link.
struct SavedConfirmationView: View {
    @Environment(\.palette) private var palette
    let title: Text
    let subtitle: String
    let tint: Color
    var backLabel: LocalizedStringKey = "Back to Today"
    let backToToday: () -> Void

    /// Flips on appear, for the save's success haptic.
    @State private var shown = false

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "checkmark")
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(tint)
                .frame(width: 60, height: 60)
                .background(tint.opacity(0.18), in: .circle)
            VStack(spacing: 4) {
                title
                    .font(Theme.Fonts.screenTitle)
                    .foregroundStyle(palette.textPrimary)
                    .accessibilityIdentifier("savedTitle")
                Text(verbatim: subtitle)
                    .font(Theme.Fonts.secondary)
                    .foregroundStyle(palette.textSecondary)
                    .accessibilityIdentifier("savedSubtitle")
            }
            Button(backLabel, action: backToToday)
                .buttonStyle(TextActionStyle())
                .accessibilityIdentifier("backToTodayButton")
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .navigationBarBackButtonHidden()
        .onAppear { shown = true }
        .sensoryFeedback(.success, trigger: shown)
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

/// A sheet's title row: the kind's icon in its tinted circle, the title and a subtitle.
struct SheetHeader: View {
    @Environment(\.palette) private var palette
    let image: Image
    /// The kind's palette color when nil.
    private let customTint: Color?
    private let kind: EventKind?
    let title: LocalizedStringKey
    var subtitle: Text?
    var subtitleId: String?

    init(kind: EventKind, title: LocalizedStringKey, subtitle: Text? = nil, subtitleId: String? = nil) {
        self.image = kind.image
        self.kind = kind
        self.customTint = nil
        self.title = title
        self.subtitle = subtitle
        self.subtitleId = subtitleId
    }

    init(image: Image, tint: Color, title: LocalizedStringKey, subtitle: Text? = nil, subtitleId: String? = nil) {
        self.image = image
        self.kind = nil
        self.customTint = tint
        self.title = title
        self.subtitle = subtitle
        self.subtitleId = subtitleId
    }

    private var tint: Color { customTint ?? kind.map { palette.tint($0) } ?? palette.sage }

    var body: some View {
        HStack(spacing: 12) {
            image
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 36, height: 36)
                .background(tint.opacity(0.16), in: .circle)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(Theme.Fonts.cardTitle)
                    .foregroundStyle(palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                subtitle?
                    .font(Theme.Fonts.secondary)
                    .foregroundStyle(palette.textSecondary)
                    .accessibilityIdentifier(subtitleId ?? "")
            }
            Spacer(minLength: 0)
        }
    }
}

extension View {
    /// A log sheet or drawer over Today: a detent that fits its content, so no empty band shows
    /// under its buttons, and a drag indicator.
    func fittedSheet() -> some View {
        modifier(FittedSheet())
    }
}

private struct FittedSheet: ViewModifier {
    @Environment(\.palette) private var palette
    @State private var height: CGFloat = 320
    @State private var overflows = false

    func body(content: Content) -> some View {
        // Scrolls only when it is taller than the screen, at large text sizes: a scroll view that has
        // nothing to scroll makes a quick flick up close the sheet.
        ScrollView {
            content
                .padding(.horizontal, Theme.Spacing.screenHorizontal)
                .padding(.top, 28)
                .padding(.bottom, 12)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.height
                } action: {
                    height = $0
                }
        }
        .scrollDisabled(!overflows)
        .onScrollGeometryChange(for: Bool.self) {
            $0.contentSize.height > $0.containerSize.height + 1
        } action: {
            overflows = $1
        }
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .presentationBackground(palette.bg)
    }
}

// MARK: Sleep

/// The running sleep's drawer, from the bar, the filled Sleep card and the LIVE row: elapsed time,
/// the start-time editor, Sounds (SWF-74), the baby monitor (SWF-156) and Stop.
struct RunningSleepView: View {
    @Environment(\.palette) private var palette
    let store: TodayStore
    let format: TodayFormat
    /// Swaps this drawer for the Sounds sheet: one sheet at a time.
    let openSounds: () -> Void
    /// The same for the baby monitor.
    let openMonitor: () -> Void

    @State private var model: RunningSleepModel
    @State private var now = AppClock.now()
    @State private var chipTaps = 0
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    init(
        store: TodayStore, format: TodayFormat, openSounds: @escaping () -> Void, openMonitor: @escaping () -> Void
    ) {
        self.store = store
        self.format = format
        self.openSounds = openSounds
        self.openMonitor = openMonitor
        _model = State(initialValue: RunningSleepModel(store: store))
    }

    var body: some View {
        Group {
            switch model.phase {
            case .loading:
                ProgressView().tint(palette.tint(.sleep)).frame(maxWidth: .infinity).padding(.vertical, 40)
            case .running(_, let startedAt):
                running(startedAt)
            case .saved(let saved):
                SavedConfirmationView(
                    title: Text(
                        verbatim: format.savedSleepTitle(
                            startedAt: saved.startedAt, endedAt: saved.endedAt, kind: saved.kind,
                            nightWindow: store.nightWindow)),
                    subtitle: format.savedSleep(
                        minutes: saved.minutes, startedAt: saved.startedAt, endedAt: saved.endedAt),
                    tint: palette.tint(.sleep),
                    backToToday: { dismiss() }
                )
            case .gone:
                Color.clear.frame(height: 1).onAppear { dismiss() }
            }
        }
        .task { await model.load() }
        // The elapsed time shows minutes: re-render when its rounded minute flips, only in front.
        .task(id: "\(scenePhase == .active)-\(runningStartedAt?.timeIntervalSince1970 ?? 0)") {
            guard scenePhase == .active, !AppClock.isUITest, let start = runningStartedAt else { return }
            while true {
                let next = ActiveClockSchedule.nextMinuteFlip(after: AppClock.now(), anchor: start)
                do { try await Task.sleep(for: .seconds(next.timeIntervalSince(AppClock.now()))) } catch { return }
                now = AppClock.now()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { now = AppClock.now() }
        }
        // A note typed and then swiped away is kept too.
        .onDisappear { Task { await model.saveNote() } }
        .sensoryFeedback(.selection, trigger: chipTaps)
        .sensoryFeedback(trigger: model.error) { _, error in error == nil ? nil : .error }
    }

    private var runningStartedAt: Date? {
        if case .running(_, let startedAt) = model.phase { startedAt } else { nil }
    }

    private func running(_ startedAt: Date) -> some View {
        VStack(spacing: 14) {
            SheetHeader(
                image: EventKind.sleep.image, tint: palette.tint(.sleep),
                title: "\(store.selectedBaby?.name ?? "") is sleeping",
                subtitle: Text(verbatim: format.sleepingSubtitle(startedAt, now: now)),
                subtitleId: "sleepStartedAgo"
            )
            Text(verbatim: format.elapsedSince(startedAt, now: now))
                .font(Theme.Fonts.timer)
                .monospacedDigit()
                .foregroundStyle(palette.tint(.sleep))
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)
            if model.editingStart == nil {
                VStack(spacing: 0) {
                    startRow(startedAt)
                    Divider().overlay(palette.divider)
                    noteRow
                    Divider().overlay(palette.divider)
                    NightSleepToggle(
                        isOn: Binding(
                            get: { model.isNight(now: now) }, set: { on in Task { await model.setNight(on) } })
                    )
                    .disabled(model.pending)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
                .background(palette.surface, in: .rect(cornerRadius: Theme.Radius.card))
            } else {
                startEditor
            }
            ErrorText(error: model.error)
            if model.editingStart == nil {
                SoundsRow(player: store.session.noise, format: format, open: openSounds)
                MonitorRow(monitor: store.session.monitor, format: format, open: openMonitor)
            }
            Button {
                Task { await model.stop() }
            } label: {
                PendingLabel(
                    title: "Stop sleep", pending: model.pending && model.editingStart == nil, tint: palette.bg)
            }
            .buttonStyle(PrimaryButtonStyle(tint: palette.tint(.sleep)))
            .disabled(model.pending || model.editingStart != nil)
            .accessibilityIdentifier("stopSleepButton")
        }
    }

    /// `Started 14:12`, the -5/-10/-15 min chips (each saves at once) and the wheel editor.
    private func startRow(_ startedAt: Date) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                startedLabel(startedAt)
                Spacer(minLength: 4)
                chips
            }
            VStack(alignment: .leading, spacing: 8) {
                startedLabel(startedAt)
                chips
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private func startedLabel(_ startedAt: Date) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("Started").font(Theme.Fonts.caption).foregroundStyle(palette.textSecondary)
            Text(verbatim: TodayFormat.clockTime(startedAt))
                .font(Theme.Fonts.secondary.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(palette.textPrimary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("sleepStartedAt")
    }

    private var chips: some View {
        HStack(spacing: 8) {
            ForEach([5, 10, 15], id: \.self) { minutes in
                Button {
                    chipTaps += 1
                    Task { await model.backdate(minutes: minutes) }
                } label: {
                    Text(verbatim: "-\(minutes)m")
                        .font(Theme.Fonts.rowTime.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(palette.tint(.sleep))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .background(palette.tint(.sleep).opacity(0.14), in: .capsule)
                }
                .buttonStyle(.plain)
                .disabled(model.pending)
                .accessibilityLabel(Text("Started \(minutes) minutes earlier"))
                .accessibilityIdentifier("backdate-\(minutes)")
            }
            Button {
                model.openEditor()
            } label: {
                Image(systemName: "clock")
                    .font(Theme.Fonts.row)
                    .foregroundStyle(palette.textSecondary)
                    .frame(width: 32, height: 30)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(model.pending)
            .accessibilityLabel(Text("Change start time"))
            .accessibilityIdentifier("changeStartButton")
        }
    }

    /// Saved on submit, and before Stop.
    private var noteRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "note.text")
                .font(Theme.Fonts.row)
                .foregroundStyle(palette.textSecondary)
                .frame(width: 22)
                .accessibilityHidden(true)
            TextField(
                text: $model.note, prompt: Text("Add a note").foregroundStyle(palette.textTertiary),
                axis: .vertical
            ) {
                Text("Note")
            }
            .lineLimit(1...3)
            .submitLabel(.done)
            .font(Theme.Fonts.secondary)
            .foregroundStyle(palette.textPrimary)
            // A vertical field takes Return as a newline: treat it as submit.
            .onChange(of: model.note) { _, text in
                guard text.contains("\n") else { return }
                model.note = text.replacingOccurrences(of: "\n", with: "")
                Task { await model.saveNote() }
            }
            .accessibilityIdentifier("runningSleepNoteField")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
    }

    private var startEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Start time")
                .font(Theme.Fonts.caption)
                .foregroundStyle(palette.textSecondary)
            DatePicker(
                "Start time",
                selection: Binding(get: { model.editingStart ?? now }, set: { model.editingStart = $0 }),
                in: ...RunningSleepModel.latestPickableStart(now: now),
                displayedComponents: [.date, .hourAndMinute]
            )
            .datePickerStyle(.wheel)
            .labelsHidden()
            .frame(maxWidth: .infinity)
            .appTimePicker()
            .disabled(model.pending)
            .accessibilityIdentifier("startTimePicker")
            HStack(spacing: 16) {
                Spacer()
                Button("Cancel") { model.cancelEditor() }
                    .buttonStyle(TextActionStyle(muted: true))
                    .disabled(model.pending)
                    .accessibilityIdentifier("cancelStartButton")
                Button {
                    Task { await model.saveStart() }
                } label: {
                    Text("Save")
                }
                .buttonStyle(TextActionStyle(tint: palette.tint(.sleep)))
                .disabled(model.pending)
                .accessibilityIdentifier("saveStartButton")
            }
        }
    }
}

/// A sleep that already ended (SWF-68), from the Sleep button's long-press menu: Edit sleep's layout
/// without Delete (SWF-172).
struct PastSleepView: View {
    @Environment(\.palette) private var palette
    let store: TodayStore
    let format: TodayFormat

    @State private var model: PastSleepModel
    @Environment(\.dismiss) private var dismiss

    init(store: TodayStore, format: TodayFormat) {
        self.store = store
        self.format = format
        _model = State(initialValue: PastSleepModel(store: store, clock: AppClock.now))
    }

    var body: some View {
        if let saved = model.saved {
            SavedConfirmationView(
                title: Text(
                    verbatim: format.savedSleepTitle(
                        startedAt: saved.startedAt, endedAt: saved.endedAt, kind: saved.kind,
                        nightWindow: store.nightWindow)),
                subtitle: format.savedSleep(minutes: saved.minutes, startedAt: saved.startedAt, endedAt: saved.endedAt),
                tint: palette.tint(.sleep),
                backToToday: { dismiss() }
            )
            .fittedSheet()
        } else {
            form
        }
    }

    private var form: some View {
        NavigationStack {
            GroupedList {
                if model.error != nil {
                    ErrorText(error: model.error).clearRow()
                }
                SleepFields(
                    start: model.fellAsleep, end: model.wokeUp, kind: model.kind, nightWindow: store.nightWindow,
                    format: format, identifiers: ("fellAsleepPicker", "wokeUpPicker"),
                    setTimes: {
                        model.fellAsleep = $0
                        model.wokeUp = $1
                    },
                    setKind: { model.kind = $0 })
                NoteSection(note: $model.note, identifier: "pastSleepNoteField")
            }
            .listSectionSpacing(.compact)
            .paletteNavigationTitle(
                Text("Log past sleep"), subtitle: Text(verbatim: store.selectedBaby?.name ?? ""), inline: true
            )
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("cancelPastSleepButton")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await model.save() }
                    } label: {
                        PendingLabel(title: "Save", pending: model.pending, tint: palette.sage)
                    }
                    .accessibilityIdentifier("savePastSleepButton")
                }
            }
        }
        .tint(palette.sage)
        .disabled(model.pending)
        .presentationBackground(palette.bg)
        .sensoryFeedback(trigger: model.error) { _, error in error == nil ? nil : .error }
    }
}

/// The Time row of the bottle and diaper sheets: "Now, 12:00" until a time is picked on the wheel it
/// opens. Left alone, the event gets the moment of saving.
private struct LogTimeRow: View {
    @Environment(\.palette) private var palette
    @Binding var picked: Date?
    let birthDate: String
    let format: TodayFormat
    let tint: Color

    @State private var open = false

    var body: some View {
        TimelineView(.everyMinute) { _ in
            let now = AppClock.now()
            VStack(spacing: 0) {
                Button {
                    open.toggle()
                } label: {
                    HStack {
                        Text("Time").foregroundStyle(palette.textPrimary)
                        Spacer(minLength: 8)
                        Text(verbatim: format.logTime(picked, now: now))
                            .monospacedDigit()
                            .foregroundStyle(picked == nil ? palette.textSecondary : tint)
                    }
                    .font(Theme.Fonts.secondary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("logTimeRow")
                if open {
                    DatePicker(
                        "Time",
                        selection: Binding(
                            get: { picked ?? EventDraft.minute(now) }, set: { picked = EventDraft.minute($0) }),
                        in: InstantRules.pickable(birthDate: birthDate, now: now),
                        displayedComponents: [.date, .hourAndMinute]
                    )
                    .datePickerStyle(.wheel)
                    .labelsHidden()
                    .frame(maxWidth: .infinity)
                    .appTimePicker()
                    .accessibilityIdentifier("logTimePicker")
                }
            }
            .background(palette.surface, in: .rect(cornerRadius: Theme.Radius.card))
        }
    }
}

// MARK: Feed

/// The feed sheet: the breastfeed start buttons (and, from the Feed card, a Bottle row), then the
/// running session in the same sheet once one starts or already runs (PWA `log/feed/+page.svelte`).
struct FeedSheet: View {
    let store: TodayStore
    let format: TodayFormat
    /// From the Feed card: a Bottle row switches the sheet to the bottle form. The bar has its own
    /// Bottle button.
    let offersBottle: Bool

    private enum Step { case start, running, bottle }

    @State private var step: Step

    init(store: TodayStore, format: TodayFormat, offersBottle: Bool) {
        self.store = store
        self.format = format
        self.offersBottle = offersBottle
        let running = if case .loaded(let model) = store.content { model.activeBreastfeed != nil } else { false }
        _step = State(initialValue: running ? .running : .start)
    }

    var body: some View {
        switch step {
        case .start:
            BreastStartView(
                store: store, format: format, offersBottle: offersBottle,
                openRunning: { step = .running }, openBottle: { step = .bottle })
        case .running:
            BreastfeedView(store: store, format: format)
        case .bottle:
            BottleView(store: store, format: format)
        }
    }
}

private struct BreastStartView: View {
    @Environment(\.palette) private var palette
    let store: TodayStore
    let format: TodayFormat
    let offersBottle: Bool
    let openRunning: () -> Void
    let openBottle: () -> Void

    @State private var model: BreastStartModel

    init(
        store: TodayStore, format: TodayFormat, offersBottle: Bool, openRunning: @escaping () -> Void,
        openBottle: @escaping () -> Void
    ) {
        self.store = store
        self.format = format
        self.offersBottle = offersBottle
        self.openRunning = openRunning
        self.openBottle = openBottle
        _model = State(initialValue: BreastStartModel(store: store))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetHeader(kind: .breastfeed, title: "Log feed", subtitle: Text("\(store.selectedBaby?.name ?? "") · now"))
            if model.loaded {
                BreastStartButtons(model: model, format: format)
            } else {
                ProgressView().tint(palette.tint(.breastfeed)).frame(maxWidth: .infinity).padding(.vertical, 24)
            }
            ErrorText(error: model.error)
            if offersBottle {
                Button(action: openBottle) {
                    HStack(spacing: 12) {
                        EventKind.bottle.image
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(palette.tint(.bottle))
                            .frame(width: 36, height: 36)
                            .background(palette.badge(.bottle), in: .circle)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Bottle")
                                .font(Theme.Fonts.cardTitle)
                                .foregroundStyle(palette.textPrimary)
                            Text("Log an amount in ml")
                                .font(Theme.Fonts.secondary)
                                .foregroundStyle(palette.textSecondary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").foregroundStyle(palette.textSecondary)
                    }
                    .padding(14)
                    .background(palette.surface, in: .rect(cornerRadius: Theme.Radius.card))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("bottleOption")
            }
        }
        .task { await model.load() }
        .onChange(of: model.opensRunning) { _, opens in
            if opens { openRunning() }
        }
    }
}

struct BottleView: View {
    @Environment(\.palette) private var palette
    let store: TodayStore
    let format: TodayFormat

    @State private var preset: Int?
    @State private var customOpen = false
    @State private var customText = ""
    /// `nil` = Now.
    @State private var time: Date?
    @State private var save = SaveModel<Int>()
    @FocusState private var customFocused: Bool
    @Environment(\.dismiss) private var dismiss

    private var amount: Int? { BottleRules.amount(preset: preset, customOpen: customOpen, customText: customText) }

    var body: some View {
        if let saved = save.saved {
            SavedConfirmationView(
                title: Text("Bottle logged"), subtitle: format.savedBottle(saved, at: time, now: AppClock.now()),
                tint: palette.tint(.bottle), backToToday: { dismiss() })
        } else {
            form
        }
    }

    private var form: some View {
        VStack(spacing: 14) {
            SheetHeader(kind: .bottle, title: "Log bottle", subtitle: Text(verbatim: store.selectedBaby?.name ?? ""))
            BottlePresets(selected: customOpen ? nil : preset) {
                preset = $0
                customOpen = false
                customText = ""
            }
            .disabled(save.pending)
            if customOpen {
                TextField(text: $customText, prompt: Text("Amount (ml)").foregroundStyle(palette.textTertiary)) {
                    Text("Amount (ml)")
                }
                .keyboardType(.numberPad)
                .focused($customFocused)
                .disabled(save.pending)
                .onChange(of: customText) { _, text in
                    let clean = BottleRules.sanitize(text)
                    if clean != text { customText = clean }
                }
                .fieldBackground()
                .accessibilityIdentifier("customAmountField")
            } else {
                Button("Other amount") {
                    customOpen = true
                    preset = nil
                    customFocused = true
                }
                .buttonStyle(TextActionStyle(tint: palette.tint(.bottle)))
                .disabled(save.pending)
                .accessibilityIdentifier("customAmountButton")
            }
            LogTimeRow(
                picked: $time, birthDate: store.selectedBaby?.birthDate ?? "", format: format,
                tint: palette.tint(.bottle)
            )
            .disabled(save.pending)
            ErrorText(error: save.error)
            Button {
                guard let amount else { return }
                Task {
                    await save.save(store) { session, baby throws(FlowError) in
                        _ = try await session.logBottle(babyId: baby, amountMl: amount, at: time)
                        return amount
                    }
                }
            } label: {
                PendingLabel(title: "Save", pending: save.pending, tint: palette.bg)
            }
            .buttonStyle(PrimaryButtonStyle(tint: palette.tint(.bottle)))
            .disabled(amount == nil || save.pending)
            .accessibilityIdentifier("saveButton")
        }
    }
}

// MARK: Diaper

/// One tap on an option saves it, with the note when its field is open.
struct DiaperView: View {
    @Environment(\.palette) private var palette
    let store: TodayStore
    let format: TodayFormat

    @State private var noteOpen = false
    @State private var note = ""
    /// `nil` = Now.
    @State private var time: Date?
    @State private var saving: DiaperOption?
    @State private var save = SaveModel<DiaperOption>()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let saved = save.saved {
            SavedConfirmationView(
                title: Text("Diaper logged"), subtitle: format.savedDiaper(saved, at: time, now: AppClock.now()),
                tint: palette.tint(.diaper), backToToday: { dismiss() })
        } else {
            form
        }
    }

    private var form: some View {
        VStack(spacing: 14) {
            SheetHeader(kind: .diaper, title: "Log diaper", subtitle: Text(verbatim: store.selectedBaby?.name ?? ""))
            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible())],
                spacing: 8
            ) {
                ForEach(DiaperOption.all, id: \.self) { option in
                    Button {
                        log(option)
                    } label: {
                        tile(option)
                    }
                    .buttonStyle(.plain)
                    .disabled(save.pending)
                    .accessibilityIdentifier("diaper-\(option.type.rawValue)-\(option.size?.rawValue ?? "none")")
                }
            }
            LogTimeRow(
                picked: $time, birthDate: store.selectedBaby?.birthDate ?? "", format: format,
                tint: palette.tint(.diaper)
            )
            .disabled(save.pending)
            ErrorText(error: save.error)
            if noteOpen {
                TextField(text: $note, prompt: Text("Note").foregroundStyle(palette.textTertiary)) { Text("Note") }
                    .disabled(save.pending)
                    .fieldBackground()
                    .accessibilityIdentifier("noteField")
            } else {
                Button("Add note") { noteOpen = true }
                    .buttonStyle(TextActionStyle(tint: palette.tint(.diaper)))
                    .accessibilityIdentifier("addNoteButton")
            }
        }
    }

    private func log(_ option: DiaperOption) {
        let notes = DiaperRules.note(note, open: noteOpen)
        saving = option
        Task {
            await save.save(store) { session, baby throws(FlowError) in
                _ = try await session.logDiaper(babyId: baby, option, notes: notes, at: time)
                return option
            }
            saving = nil
        }
    }

    private func tile(_ option: DiaperOption) -> some View {
        VStack(spacing: 8) {
            Group {
                if saving == option {
                    ProgressView().tint(palette.tint(.diaper))
                } else {
                    DiaperGlyph(type: option.type)
                }
            }
            .frame(width: 24, height: 24)
            Text(verbatim: format.diaperType(option.type, size: option.size))
                .font(Theme.Fonts.secondary.weight(.semibold))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(palette.surface, in: .rect(cornerRadius: Theme.Radius.card))
        .opacity(save.pending ? 0.6 : 1)
        .contentShape(.rect)
    }
}

/// A diaper option's dot, on the log and edit screens.
struct DiaperGlyph: View {
    @Environment(\.palette) private var palette
    let type: DiaperType

    var body: some View {
        switch type {
        case .pee: Circle().fill(palette.diaperPee).padding(3)
        case .poop: Circle().fill(palette.diaperPoop).padding(3)
        case .both:
            ZStack {
                Circle().fill(palette.diaperPee).frame(width: 16).offset(x: -3)
                Circle().fill(palette.diaperPoop.opacity(0.9)).frame(width: 16).offset(x: 3)
            }
        // Disabled amber is too faint to read as an option at night.
        case .empty:
            Circle().strokeBorder(palette.isDim ? palette.textTertiary : palette.textDisabled, lineWidth: 2).padding(3)
        }
    }
}

/// "Night sleep": a parent's night/nap call on a sleep (SWF-71), on the running-sleep drawer, Edit
/// sleep and Log past sleep. Reads `\.palette`, so it dims with Ultra-Dim Night Mode.
struct NightSleepToggle: View {
    @Environment(\.palette) private var palette
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(spacing: 10) {
                Image(systemName: "moon.stars")
                    .font(Theme.Fonts.row)
                    .foregroundStyle(palette.tint(.sleep))
                    .frame(width: 22)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Night sleep")
                        .font(Theme.Fonts.secondary.weight(.semibold))
                        .foregroundStyle(palette.textPrimary)
                    Text("Counts toward the night, not a nap")
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(palette.textSecondary)
                }
            }
        }
        .tint(palette.tint(.sleep))
        .accessibilityIdentifier("nightSleepToggle")
    }
}
