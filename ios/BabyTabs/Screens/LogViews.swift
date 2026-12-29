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

/// A sheet's title row: an icon in its tinted circle, the title and a subtitle.
struct SheetHeader: View {
    @Environment(\.palette) private var palette
    let image: Image
    let tint: Color
    let title: LocalizedStringKey
    var subtitle: Text?
    var subtitleId: String?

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

/// The title of a sheet over Today, in words only: "Freja is asleep" over what is going on.
struct SheetTitle: View {
    @Environment(\.palette) private var palette
    let title: Text
    var subtitle: Text?
    var subtitleId = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            title
                .font(Theme.Fonts.hero)
                .foregroundStyle(palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            subtitle?
                .font(Theme.Fonts.secondary)
                .foregroundStyle(palette.textSecondary)
                .accessibilityIdentifier(subtitleId)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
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

/// The running sleep's drawer, from the bar, the filled Sleep card and the LIVE row: how long and until
/// when, the start time, Night sleep, a note, Sounds (SWF-74), the baby monitor (SWF-156) and Stop.
struct RunningSleepView: View {
    @Environment(\.palette) private var palette
    let store: TodayStore
    let format: TodayFormat
    /// Swaps this drawer for Room: one sheet at a time.
    let openRoom: () -> Void
    /// The same for the baby monitor.
    let openMonitor: () -> Void

    @State private var model: RunningSleepModel
    @State private var now = AppClock.now()
    @State private var chipTaps = 0
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    init(
        store: TodayStore, format: TodayFormat, openRoom: @escaping () -> Void, openMonitor: @escaping () -> Void
    ) {
        self.store = store
        self.format = format
        self.openRoom = openRoom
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
            SheetTitle(
                title: Text("\(store.selectedBaby?.name ?? "") is asleep"),
                subtitle: Text(
                    verbatim: format.sleepingSubtitle(startedAt, prediction: store.sleepPrediction, now: now)),
                subtitleId: "sleepStartedAgo")
            if model.editingStart == nil {
                VStack(spacing: 0) {
                    startRow(startedAt)
                    Divider().overlay(palette.divider)
                    earlierRow
                    Divider().overlay(palette.divider)
                    NightSleepToggle(
                        isOn: Binding(
                            get: { model.isNight(now: now) }, set: { on in Task { await model.setNight(on) } })
                    )
                    .disabled(model.pending)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    Divider().overlay(palette.divider)
                    noteRow
                }
                .background(palette.surface, in: .rect(cornerRadius: Theme.Radius.card))
            } else {
                startEditor
            }
            ErrorText(error: model.error)
            if model.editingStart == nil {
                SoundsRow(player: store.session.noise, format: format, open: openRoom)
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

    /// "Started 14:12"; a tap opens the wheel editor.
    private func startRow(_ startedAt: Date) -> some View {
        Button {
            model.openEditor()
        } label: {
            HStack {
                Text("Started")
                Spacer(minLength: 8)
                Text(verbatim: TodayFormat.clockTime(startedAt)).fontWeight(.bold).monospacedDigit()
            }
            .font(Theme.Fonts.secondary)
            .foregroundStyle(palette.textPrimary)
            .padding(.horizontal, 12)
            .padding(.vertical, 14)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(model.pending)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text("Change start time"))
        .accessibilityIdentifier("sleepStartedAt")
    }

    /// Each choice moves the start back and saves at once.
    private var earlierRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                earlierLabel
                Spacer(minLength: 4)
                chips
            }
            VStack(alignment: .leading, spacing: 8) {
                earlierLabel
                chips
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private var earlierLabel: some View {
        Text("Earlier by").font(Theme.Fonts.secondary).foregroundStyle(palette.textSecondary)
    }

    private var chips: some View {
        HStack(spacing: 8) {
            ForEach([5, 10, 15], id: \.self) { minutes in
                Button {
                    chipTaps += 1
                    Task { await model.backdate(minutes: minutes) }
                } label: {
                    Text("\(minutes) min")
                        .font(Theme.Fonts.tileValue)
                        .monospacedDigit()
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(palette.surfaceNested, in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .disabled(model.pending)
                .accessibilityLabel(Text("Started \(minutes) minutes earlier"))
                .accessibilityIdentifier("backdate-\(minutes)")
            }
        }
    }

    /// Saved on submit, and before Stop.
    private var noteRow: some View {
        // The top, not the baseline: a vertical field reports its baseline too low.
        HStack(alignment: .top, spacing: 16) {
            Text("Note").foregroundStyle(palette.textPrimary).accessibilityHidden(true)
            TextField(
                text: $model.note, prompt: Text("Add").foregroundStyle(palette.textSecondary), axis: .vertical
            ) {
                Text("Note")
            }
            .lineLimit(1...3)
            .multilineTextAlignment(.trailing)
            .submitLabel(.done)
            .foregroundStyle(palette.textPrimary)
            // A vertical field takes Return as a newline: treat it as submit.
            .onChange(of: model.note) { _, text in
                guard text.contains("\n") else { return }
                model.note = text.replacingOccurrences(of: "\n", with: "")
                Task { await model.saveNote() }
            }
            .accessibilityIdentifier("runningSleepNoteField")
        }
        .font(Theme.Fonts.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 14)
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

/// The Time row of the Feed and Diaper sheets: "Now, 12:00" until a time is picked on the wheel it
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
                Divider().overlay(palette.divider)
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
        }
    }
}

/// The Note row under Time in the Feed and Diaper sheets.
private struct LogNoteRow: View {
    @Environment(\.palette) private var palette
    @Binding var note: String

    var body: some View {
        VStack(spacing: 0) {
            Divider().overlay(palette.divider)
            NoteRow(note: $note, identifier: "noteField")
                .font(Theme.Fonts.secondary)
                .foregroundStyle(palette.textPrimary)
                .padding(.vertical, 14)
        }
    }
}

// MARK: Feed

/// The feed sheet: the types this iPhone shows, then the running session in the same sheet once one starts or already
/// runs (PWA `log/feed/+page.svelte`). A running feed can still log a bottle.
struct FeedSheet: View {
    let store: TodayStore
    let format: TodayFormat

    private enum Step { case start, running, bottle }

    @State private var step: Step

    init(store: TodayStore, format: TodayFormat) {
        self.store = store
        self.format = format
        let running = if case .loaded(let model) = store.content { model.activeBreastfeed != nil } else { false }
        _step = State(initialValue: running ? .running : .start)
    }

    var body: some View {
        switch step {
        case .start: LogFeedView(store: store, format: format, openRunning: { step = .running })
        case .running:
            BreastfeedView(
                store: store, format: format,
                logBottle: logsBottle ? { step = .bottle } : nil)
        case .bottle: LogFeedView(store: store, format: format, openRunning: nil)
        }
    }

    private var logsBottle: Bool {
        TodayRules.tracks(store.preferences, .feed)
            && !FeedTypeRules.groups(shown: store.session.profile.shownFeedTypes, breastfeedRuns: true).isEmpty
    }
}

/// What can be logged, a titled group each: breast, and a bottle and solids that one tap saves, with the picked
/// time. The note goes with any of them.
private struct LogFeedView: View {
    @Environment(\.palette) private var palette
    let store: TodayStore
    let format: TodayFormat
    /// Shows a breastfeed that runs; `nil` leaves the breast out, while one already does.
    let openRunning: (() -> Void)?

    @State private var model: LogFeedModel
    /// When the bottle or solids were given; `nil` = now.
    @State private var time: Date?
    @State private var customOpen = false
    @State private var customText = ""
    @FocusState private var customFocused: Bool
    @Environment(\.dismiss) private var dismiss

    init(store: TodayStore, format: TodayFormat, openRunning: (() -> Void)?) {
        self.store = store
        self.format = format
        self.openRunning = openRunning
        _model = State(initialValue: LogFeedModel(store: store))
    }

    var body: some View {
        switch model.saved {
        case .bottle(let amount):
            SavedConfirmationView(
                title: Text("Bottle logged"), subtitle: format.savedBottle(amount, at: time, now: AppClock.now()),
                tint: palette.tint(.bottle), backToToday: { dismiss() })
        case .solids(let size):
            SavedConfirmationView(
                title: Text("Solids logged"), subtitle: format.savedSolids(size, at: time, now: AppClock.now()),
                tint: palette.tint(.solids), backToToday: { dismiss() })
        case nil:
            form
        }
    }

    private var groups: [FeedType] {
        FeedTypeRules.groups(shown: store.session.profile.shownFeedTypes, breastfeedRuns: openRunning == nil)
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 18) {
            SheetTitle(
                title: Text(openRunning == nil ? "Log bottle" : "Log feed"),
                subtitle: Text(verbatim: store.selectedBaby?.name ?? ""))
            if groups.contains(.breast) {
                group(time == nil ? "Breast" : "Breast, starts now") {
                    BreastStartButtons(model: model, format: format)
                }
            }
            if groups.contains(.bottle) {
                group("Bottle, tap to save") {
                    BottlePresets(selected: customOpen ? nil : savingAmount) { log(.bottle($0)) }
                    otherAmount
                }
                .disabled(model.isBusy)
            }
            if groups.contains(.solids) {
                group("Solids, tap to save") {
                    SolidsSizes(selected: savingSize, format: format) { log(.solids($0)) }
                }
                .disabled(model.isBusy)
            }
            if FeedTypeRules.showsTimeAndNote(groups) {
                VStack(spacing: 0) {
                    LogTimeRow(
                        picked: $time, birthDate: store.selectedBaby?.birthDate ?? "", format: format,
                        tint: palette.tint(groups.contains(.bottle) ? .bottle : .solids))
                    LogNoteRow(note: $model.note)
                }
                .disabled(model.isBusy)
            }
            ErrorText(error: model.error)
        }
        // On the whole form: a breastfeed started elsewhere opens also when this iPhone hides the breast.
        .task { if openRunning != nil { await model.load() } }
        .onChange(of: model.opensRunning) { _, opens in
            if opens { openRunning?() }
        }
        .sensoryFeedback(trigger: model.error) { _, error in error == nil ? nil : .error }
    }

    private var savingAmount: Int? {
        if case .bottle(let amount) = model.saving { amount } else { nil }
    }

    private var savingSize: SolidsSize? {
        if case .solids(let size) = model.saving { size } else { nil }
    }

    private func group(_ title: LocalizedStringKey, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(Theme.Fonts.tileValue)
                .foregroundStyle(palette.textSecondary)
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }

    @ViewBuilder
    private var otherAmount: some View {
        if customOpen {
            let amount = BottleRules.amount(preset: nil, customOpen: true, customText: customText)
            HStack(spacing: 8) {
                TextField(text: $customText, prompt: Text("Amount (ml)").foregroundStyle(palette.textTertiary)) {
                    Text("Amount (ml)")
                }
                .keyboardType(.numberPad)
                .focused($customFocused)
                .onChange(of: customText) { _, text in
                    let clean = BottleRules.sanitize(text)
                    if clean != text { customText = clean }
                }
                .fieldBackground()
                .accessibilityIdentifier("customAmountField")
                Button {
                    if let amount { log(.bottle(amount)) }
                } label: {
                    PendingLabel(title: "Save", pending: savingAmount != nil, tint: palette.bg)
                        .font(Theme.Fonts.button)
                        .foregroundStyle(palette.bg)
                        .padding(.horizontal, 28)
                        .padding(.vertical, 14)
                        .background(palette.tint(.bottle), in: .rect(cornerRadius: Theme.Radius.card))
                        .opacity(amount == nil ? 0.5 : 1)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(amount == nil)
                .accessibilityIdentifier("saveButton")
            }
        } else {
            OtherAmountButton {
                customOpen = true
                customFocused = true
            }
        }
    }

    private func log(_ entry: LogFeedModel.Entry) {
        Task { await model.log(entry, at: time) }
    }
}

// MARK: Diaper

/// One tap on an option saves it, with the picked time and the note.
struct DiaperView: View {
    @Environment(\.palette) private var palette
    let store: TodayStore
    let format: TodayFormat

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
        VStack(spacing: 18) {
            SheetTitle(
                title: Text("Log diaper, tap to save"), subtitle: Text(verbatim: store.selectedBaby?.name ?? ""))
            DiaperOptions(selected: saving, format: format, select: log)
            VStack(spacing: 0) {
                LogTimeRow(
                    picked: $time, birthDate: store.selectedBaby?.birthDate ?? "", format: format,
                    tint: palette.tint(.diaper))
                LogNoteRow(note: $note)
            }
            ErrorText(error: save.error)
        }
        .disabled(save.pending)
        .sensoryFeedback(trigger: save.error) { _, error in error == nil ? nil : .error }
    }

    private func log(_ option: DiaperOption) {
        let notes = NoteRules.trimmed(note)
        Task {
            guard !save.pending, save.saved == nil else { return }
            saving = option
            await save.save(store) { session, baby throws(FlowError) in
                _ = try await session.logDiaper(babyId: baby, option, notes: notes, at: time)
                return option
            }
            saving = nil
        }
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
