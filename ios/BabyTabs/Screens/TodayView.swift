import BabyTabsCore
import SwiftUI

/// The screens Today pushes.
enum TodayDestination: Hashable {
    case charts, development
    case settings, settingsAccount, settingsHousehold, settingsBabies, addBaby
    case editBaby(UUID)
}

/// The log sheets and running drawers Today presents over itself (SWF-25 D3).
enum LogSheet: String, Identifiable {
    case sleep, pastSleep, breastfeed, feed, bottle, diaper, sounds, monitor
    var id: String { rawValue }

    var accessibilityId: String {
        switch self {
        case .sleep, .breastfeed: "runningDrawer"
        case .sounds: "soundsSheet"
        case .monitor: "monitorSheet"
        default: "logSheet"
        }
    }
}

/// The hub in direction D (SWF-24/25): header, development line, the Sleep card (SWF-78), the
/// read-only status list (SWF-57)
/// and rail timeline, and the quick-action bar pinned to the bottom. A past day's status list shows
/// only its totals, and the bar logs for today from anywhere.
struct TodayView: View {
    let session: AppSession

    @State private var store: TodayStore
    @State private var settings: SettingsStore
    @State private var now = AppClock.now()
    @State private var path: [TodayDestination] = []
    @State private var editing: EventDraft?
    @State private var sheet: LogSheet?
    @State private var showingSleepPlan = false
    /// The baby station covers Today; closed, it keeps running.
    @State private var showingStation = false
    /// The row whose long-press Delete awaits confirmation.
    @State private var confirmingDelete: String?
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase

    init(session: AppSession) {
        self.session = session
        _store = State(initialValue: TodayStore(session: session, clock: AppClock.now))
        _settings = State(initialValue: SettingsStore(session: session))
    }

    /// Ultra-Dim when the per-iPhone setting says so at `now` (re-read every minute and on
    /// foreground), for every sheet and pushed screen (SWF-115). Its schedule follows the selected
    /// baby's night window unless this iPhone set its own (SWF-114); the session's copy of the baby
    /// moves as soon as Settings saves a new window.
    private var palette: Palette {
        let window = session.household?.babies.first { $0.id == store.selectedBabyId }?.nightWindow
        return Palette.current(session.profile.nightMode, at: now, window: window ?? store.nightWindow)
    }

    private var format: TodayFormat {
        TodayFormat(language: locale.language.languageCode?.identifier == "sv" ? "sv" : "en")
    }

    private var monitor: BabyMonitor { session.monitor }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if let baby = store.selectedBaby {
                        header(baby)
                        MonitorBanner(monitor: monitor, format: format, open: openMonitor)
                        if let card = store.developmentCard(today: AppTimeZone.appDateString(at: now)) {
                            DevelopmentLine(content: card, format: DevelopmentFormat(language: format.language))
                        }
                        dayContent
                    } else if case .failed(let error) = store.content {
                        failure(error)
                    } else {
                        ProgressView().tint(palette.sage).frame(maxWidth: .infinity).padding(.top, 80)
                    }
                }
                .padding(.horizontal, Theme.Spacing.screenHorizontal)
                .padding(.top, 8)
                .padding(.bottom, 12)
            }
            .refreshable {
                await store.refresh()
                await store.loadDevelopment()
            }
            .background(palette.bg)
            .toolbar(.hidden, for: .navigationBar)
            // The scroll content ends above the bar, so the last row is never under it.
            .safeAreaInset(edge: .bottom) { quickActions }
            .navigationDestination(for: TodayDestination.self) { destination in
                destinationView(destination)
            }
        }
        .environment(\.palette, palette)
        .tint(palette.sage)
        .sheet(item: $sheet) { sheet in
            Group {
                switch sheet {
                case .sleep:
                    RunningSleepView(
                        store: store, format: format, openSounds: { self.sheet = .sounds }, openMonitor: openMonitor
                    )
                    // Another baby's sleep is another drawer, never the old one under a new name.
                    .id(store.selectedBabyId)
                    .fittedSheet()
                // A full sheet with its own bar, like Edit sleep.
                case .pastSleep: PastSleepView(store: store, format: format)
                case .breastfeed: FeedSheet(store: store, format: format, offersBottle: false).fittedSheet()
                case .feed: FeedSheet(store: store, format: format, offersBottle: true).fittedSheet()
                case .bottle: BottleView(store: store, format: format).fittedSheet()
                case .diaper: DiaperView(store: store, format: format).fittedSheet()
                case .sounds: SoundsSheet(player: session.noise, format: format).fittedSheet()
                case .monitor: MonitorSheet(store: store, format: format, now: now).fittedSheet()
                }
            }
            .environment(\.palette, palette)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(sheet.accessibilityId)
        }
        .sheet(item: $editing) { draft in
            EditEventSheet(store: store, draft: draft, format: format)
                .environment(\.palette, palette)
        }
        .sheet(isPresented: $showingSleepPlan) {
            if let prediction = store.sleepPrediction {
                ScrollView {
                    SleepPlanSheet(
                        prediction: prediction, format: format, store: store, now: now, daySleep: daySleep,
                        leapNote: SleepPlanLeapNote(store.developmentCard(today: AppTimeZone.appDateString(at: now)))
                    ) {
                        showingSleepPlan = false
                    }
                    .padding(.horizontal, Theme.Spacing.screenHorizontal)
                    .padding(.top, 28)
                    .padding(.bottom, 12)
                }
                // Taller than the screen with the day card and controls (SWF-72): it scrolls.
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationBackground(palette.bg)
                .environment(\.palette, palette)
            }
        }
        .fullScreenCover(isPresented: $showingStation) {
            if let station = monitor.station {
                BabyStationView(monitor: monitor, station: station, session: session, format: format, now: now) {
                    showingStation = false
                }
            }
        }
        // The station takes over the screen as it starts, and leaves with it.
        .onChange(of: monitor.station?.babyId, initial: true) { _, babyId in
            if babyId != nil { openMonitor() } else { showingStation = false }
        }
        // `RootView` says why.
        .onChange(of: monitor.lostHousehold) { _, isLost in
            if isLost, sheet == .monitor { sheet = nil }
        }
        // A tapped monitor notification.
        .onChange(of: session.openMonitorRequest, initial: true) {
            guard session.takeOpenMonitorRequest() else { return }
            path = []
            openMonitor()
        }
        .deleteConfirmation(
            isPresented: Binding(get: { confirmingDelete != nil }, set: { if !$0 { confirmingDelete = nil } })
        ) {
            guard let id = confirmingDelete else { return }
            Task { await store.deleteEvent(id: id) }
        }
        // One sheet at a time: opening one closes the other.
        .onChange(of: sheet) { _, new in
            if new != nil {
                editing = nil
                showingSleepPlan = false
                showingStation = false
            }
        }
        .onChange(of: showingStation) { _, new in
            if new {
                sheet = nil
                editing = nil
                showingSleepPlan = false
            }
        }
        .onChange(of: editing) { _, new in
            if new != nil {
                sheet = nil
                showingSleepPlan = false
            }
        }
        .onChange(of: showingSleepPlan) { _, new in
            if new {
                sheet = nil
                editing = nil
            }
        }
        // A drawer acts for the baby it opened on; the monitor keeps to the one it listens to, and the
        // running sleep reloads for the new baby (a tapped card opens it while switching).
        .onChange(of: store.selectedBabyId) {
            if sheet != .monitor, sheet != .sleep { sheet = nil }
            showingSleepPlan = false
        }
        .onChange(of: path) { old, new in
            // Back from Settings (spec D1): preferences, babies and names changed there show at once.
            if old.contains(.settings), !new.contains(.settings) {
                Task {
                    await store.refresh()
                    await store.loadDevelopment()
                }
            }
            // Back from Development: its mark changes and a due date added there move the card, and
            // a due date also moves the nap prediction's age prior.
            if old.contains(.development), !new.contains(.development) {
                Task {
                    await store.refresh()
                    await store.loadDevelopment()
                }
            }
        }
        .sensoryFeedback(trigger: store.sleepWrite) { _, write in write.failed ? .error : .success }
        .task { await store.start() }
        // The card's due date and marks, again whenever the baby or the tracking switch changes.
        .task(id: "\(store.selectedBabyId?.uuidString ?? "")-\(store.preferences?.trackDevelopment == true)") {
            await store.loadDevelopment()
        }
        // Today shows minutes, not seconds: re-render on each wall-clock minute (palette, greeting,
        // the day) and just after the prediction's window passes (SWF-71). Only while in front:
        // white noise keeps the app running all night in the background (SWF-113).
        .task(id: "\(scenePhase == .active)-\(store.sleepPrediction?.recomputeAt?.timeIntervalSince1970 ?? 0)") {
            guard scenePhase == .active, !AppClock.isUITest else { return }
            while true {
                let next = ActiveClockSchedule.nextTodayTick(
                    after: AppClock.now(), recomputeAt: store.sleepPrediction?.recomputeAt)
                do { try await Task.sleep(for: .seconds(next.timeIntervalSince(AppClock.now()))) } catch { return }
                now = AppClock.now()
                await store.recomputePredictionIfDue()
                await store.refreshIfDayChanged()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                now = AppClock.now()
                Task {
                    await store.refreshIfStale()
                    // A window that passed in the background, even when the day is fresh.
                    await store.recomputePredictionIfDue()
                    await store.refreshIfDayChanged()
                }
            }
        }
        // A tapped reminder, card or widget, once Today has its babies (a cold launch).
        .onChange(of: store.selectedBabyId == nil ? nil : session.openBabyRequest, initial: true) {
            if store.selectedBabyId != nil { openRequestedBaby() }
        }
        // Another caregiver's changes arrived.
        .onChange(of: store.session.syncGeneration) {
            Task {
                await store.refresh()
                await store.loadDevelopment()
            }
        }
    }

    @ViewBuilder
    private func destinationView(_ destination: TodayDestination) -> some View {
        switch destination {
        case .charts:
            if let baby = store.selectedBaby {
                ChartsView(store: store, format: format, baby: baby)
            }
        case .development:
            if let baby = store.selectedBaby {
                DevelopmentView(
                    session: session, babyId: baby.id, format: DevelopmentFormat(language: format.language)
                ) {
                    path.append(.editBaby(baby.id))
                }
            }
        case .settings: SettingsHomeView(session: session)
        case .settingsAccount: AccountView(session: session)
        case .settingsHousehold: SettingsHouseholdView(store: settings, format: format)
        case .settingsBabies: SettingsBabiesView(store: settings, format: format)
        case .addBaby: SettingsBabyFormView(session: session, babyId: nil)
        case .editBaby(let id): SettingsBabyFormView(session: session, babyId: id)
        }
    }

    /// Today for the baby that was tapped; from its card or widget also the running sleep, over whatever
    /// was open (SWF-169 AC6).
    private func openRequestedBaby() {
        guard let request = session.takeOpenBabyRequest() else { return }
        path = []
        sheet = nil
        showingSleepPlan = false
        if request.showsRunningSleep {
            editing = nil
            confirmingDelete = nil
            showingStation = false
        }
        Task {
            if request.showsRunningSleep { await store.showToday() }
            await store.selectBaby(request.babyId)
            if request.showsRunningSleep, store.selectedBabyId == request.babyId,
                session.runningSleep(babyId: request.babyId) != nil
            {
                sheet = .sleep
            }
        }
    }

    /// Opens a sheet for today: from a past day the view first comes back, so the new row shows.
    private func open(_ log: LogSheet) {
        sheet = log
        Task { await store.showToday() }
    }

    /// The baby station's screen while this iPhone is one, else the monitor sheet.
    private func openMonitor() {
        if monitor.station != nil { showingStation = true } else { sheet = .monitor }
    }

    /// A one-tap action, for today.
    private func perform(_ action: @escaping () async -> Void) {
        Task {
            await store.showToday()
            await action()
        }
    }

    // MARK: Quick actions

    @ViewBuilder
    private var quickActions: some View {
        let model: TodayViewModel? = if case .loaded(let model) = store.content { model } else { nil }
        let running = RunningSessions(sleep: model?.runningSleepStartedAt != nil, feed: model?.activeBreastfeed != nil)
        let kinds = store.selectedBaby == nil ? [] : TodayRules.quickActionKinds(store.preferences, running: running)
        if !kinds.isEmpty {
            QuickActionBar(
                kinds: kinds, running: running, vitaminDGiven: model?.vitaminD != nil, pending: store.pendingTile
            ) { kind in
                switch kind {
                case .sleep: running.sleep ? open(.sleep) : perform(store.toggleSleep)
                case .breastfeed: open(.breastfeed)
                case .bottle: open(.bottle)
                case .diaper: open(.diaper)
                case .vitaminD: perform(store.logVitaminD)
                }
            } sleepMenu: { item in
                switch item {
                case .startNow: perform(store.toggleSleep)
                case .startedTenMinutesAgo: perform { await store.startSleep(minutesAgo: 10) }
                case .logPastSleep: open(.pastSleep)
                }
            }
        }
    }

    // MARK: Header

    private func header(_ baby: Baby) -> some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: format.greeting(now))
                    .font(Theme.Fonts.rowTime)
                    .foregroundStyle(palette.textSecondary)
                // A long name gets the whole width beside the four buttons, with the age below it.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        babyName(baby)
                        babyAge(baby)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        babyName(baby).minimumScaleFactor(0.75)
                        babyAge(baby)
                    }
                }
                .lineLimit(1)
            }
            Spacer(minLength: 8)
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    monitorButton
                    soundsButton
                    headerLink(.charts, symbol: "chart.bar.xaxis", label: "Trends", id: "trendsButton")
                    headerLink(.settings, symbol: "person.crop.circle", label: "Account", id: "accountButton")
                }
            }
        }
    }

    private func babyAge(_ baby: Baby) -> some View {
        Text(verbatim: format.babyAge(birthDate: baby.birthDate, now: now))
            .font(Theme.Fonts.rowTime)
            .foregroundStyle(palette.textSecondary)
            .accessibilityIdentifier("babyAge")
    }

    @ViewBuilder
    private func babyName(_ baby: Baby) -> some View {
        let name = Text(verbatim: baby.name)
            .font(Theme.Fonts.screenTitle)
            .foregroundStyle(palette.textPrimary)
        if store.babies.count > 1 {
            Menu {
                ForEach(store.babies, id: \.id) { option in
                    Button {
                        Task { await store.selectBaby(option.id) }
                    } label: {
                        if option.id == baby.id {
                            Label {
                                Text(verbatim: option.name)
                            } icon: {
                                Image(systemName: "checkmark")
                            }
                        } else {
                            Text(verbatim: option.name)
                        }
                    }
                    .accessibilityIdentifier("babyOption-\(option.name)")
                }
            } label: {
                HStack(spacing: 4) {
                    name.accessibilityIdentifier("homeBabyName")
                    Image(systemName: "chevron.down")
                        .font(Theme.Fonts.micro)
                        .foregroundStyle(palette.textSecondary)
                }
            }
            .accessibilityLabel(Text(verbatim: baby.name))
            .accessibilityHint(Text("Choose baby"))
            .accessibilityIdentifier("babyPicker")
        } else {
            name.accessibilityIdentifier("homeBabyName")
        }
    }

    /// Opens the baby monitor (SWF-156); tinted, with a dot for how it is going, while it runs.
    @ViewBuilder
    private var monitorButton: some View {
        let condition = monitor.parent?.condition
        let isActive = condition != nil || monitor.station != nil
        let dot =
            condition == .reconnecting
            ? palette.warning : condition?.isListening == false ? palette.danger : palette.sage
        let button = Button(action: openMonitor) {
            Image(systemName: "mic")
                .font(.body.weight(.semibold))
                .frame(width: 24, height: 24)
        }
        Group {
            if isActive {
                button.buttonStyle(.plain)
                    .foregroundStyle(palette.tint(.sleep))
                    .frame(width: 44, height: 44)
                    .background(palette.badge(.sleep), in: .circle)
                    .overlay { Circle().strokeBorder(palette.tint(.sleep).opacity(0.6)) }
                    .overlay(alignment: .topTrailing) {
                        Circle()
                            .fill(dot)
                            .frame(width: 9, height: 9)
                            .padding(2)
                    }
            } else if palette.isDim {
                button.buttonStyle(.plain)
                    .foregroundStyle(palette.textSecondary)
                    .frame(width: 44, height: 44)
                    .background(palette.surface, in: .circle)
            } else {
                button.buttonStyle(.glass).buttonBorderShape(.circle).tint(palette.textPrimary)
            }
        }
        .accessibilityLabel(Text("Baby monitor"))
        .accessibilityValue(Text(isActive ? "On" : "Off"))
        .accessibilityIdentifier("monitorButton")
    }

    /// Opens Sounds (SWF-74); a solid sleep-tint circle while a sound plays.
    @ViewBuilder
    private var soundsButton: some View {
        let playing = session.noise.isPlaying
        let button = Button {
            sheet = .sounds
        } label: {
            Image(systemName: "waveform")
                .font(.body.weight(.semibold))
                .frame(width: 24, height: 24)
        }
        Group {
            if playing {
                button.buttonStyle(.plain)
                    .foregroundStyle(palette.bg)
                    .frame(width: 44, height: 44)
                    .background(palette.tint(.sleep), in: .circle)
            } else if palette.isDim {
                button.buttonStyle(.plain)
                    .foregroundStyle(palette.textSecondary)
                    .frame(width: 44, height: 44)
                    .background(palette.surface, in: .circle)
            } else {
                button.buttonStyle(.glass).buttonBorderShape(.circle).tint(palette.textPrimary)
            }
        }
        .accessibilityLabel(Text("Sounds"))
        .accessibilityValue(Text(playing ? "Playing" : "Not playing"))
        .accessibilityIdentifier("soundsButton")
    }

    /// A glass circle; a flat near-black one in Ultra-Dim.
    @ViewBuilder
    private func headerLink(_ destination: TodayDestination, symbol: String, label: LocalizedStringKey, id: String)
        -> some View
    {
        let link = NavigationLink(value: destination) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .frame(width: 24, height: 24)
        }
        Group {
            if palette.isDim {
                link.buttonStyle(.plain)
                    .foregroundStyle(palette.textSecondary)
                    .frame(width: 44, height: 44)
                    .background(palette.surface, in: .circle)
            } else {
                link.buttonStyle(.glass).buttonBorderShape(.circle).tint(palette.textPrimary)
            }
        }
        .accessibilityLabel(Text(label))
        .accessibilityIdentifier(id)
    }

    // MARK: The selected day

    @ViewBuilder
    private var dayContent: some View {
        switch store.content {
        case .loading:
            DaySwitcher(store: store, format: format, today: AppTimeZone.appDateString(at: now))
            ProgressView().tint(palette.sage).frame(maxWidth: .infinity).padding(.vertical, 32)
        case .failed(let error):
            DaySwitcher(store: store, format: format, today: AppTimeZone.appDateString(at: now))
            failure(error)
        case .loaded(let model):
            loadedDay(model)
        }
    }

    /// The current day's totals as the Sleep card computes them, for the Sleep plan.
    private var daySleep: DaySleep? {
        guard store.followsToday, case .loaded(let model) = store.content else { return nil }
        return DaySleep(
            day: model.day,
            totals: TodayRules.buildDailyTotals(
                model.events, now: now, predicted: store.sleepPrediction?.state, nightWindow: store.nightWindow))
    }

    @ViewBuilder
    private func loadedDay(_ model: TodayViewModel) -> some View {
        let layout = TodayRules.toTodayScreenLayout(model, isToday: store.followsToday)
        let isToday = store.followsToday
        let running = RunningSessions(sleep: model.runningSleepStartedAt != nil, feed: model.activeBreastfeed != nil)
        if TodayRules.showsSleepCard(store.preferences, running: running, isToday: isToday) {
            sleepCard(model)
        }
        StatusList(
            rows: format.statusRows(
                model, preferences: store.preferences, isToday: isToday, now: now, nightWindow: store.nightWindow,
                vitaminDLate: TodayRules.isVitaminDLate(
                    model.vitaminD, now: now, loaded: true, preferences: store.preferences),
                missedVitaminDYesterday: store.missedVitaminDYesterday, vitaminDPending: store.pendingTile == .vitaminD
            )
        )
        if isToday { ErrorText(error: store.tileError) }
        DaySwitcher(store: store, format: format, today: AppTimeZone.appDateString(at: now))
        if layout.showEmptyCard {
            VStack(spacing: 4) {
                Image(systemName: "moon.zzz")
                    .font(.system(size: 30))
                    .foregroundStyle(palette.tint(.sleep).opacity(0.5))
                    .padding(.bottom, 4)
                Text("Nothing logged yet today")
                    .font(Theme.Fonts.cardTitle)
                    .foregroundStyle(palette.textPrimary)
            }
            .frame(maxWidth: .infinity)
            .padding(22)
            .background(palette.surfaceAlt, in: .rect(cornerRadius: Theme.Radius.card))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("emptyCard")
        }
        if layout.showEmptyDayLine {
            Text(store.followsToday ? "Nothing logged yet today" : "Nothing logged this day")
                .font(Theme.Fonts.secondary)
                .foregroundStyle(palette.textTertiary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .accessibilityIdentifier("emptyDayLine")
        }
        ErrorText(error: store.deleteError)
        if layout.showTimeline {
            TimelineList(
                events: model.events, day: model.day, today: AppTimeZone.appDateString(at: now), format: format,
                openRunningSleep: { open(.sleep) },
                openRunningBreastfeed: { open(.breastfeed) },
                openEvent: { id in editing = store.event(id: id).flatMap(EventDraft.init) },
                deleteEvent: { confirmingDelete = $0 }
            )
            .equatable()
        }
    }

    /// Today's sleep in one card (SWF-78): it replaced the prediction line and the Sleep row.
    private func sleepCard(_ model: TodayViewModel) -> some View {
        let asleep = model.runningSleepStartedAt != nil
        let action = TodayRules.sleepCardAction(store.sleepPrediction, asleep: asleep)
        return SleepCard(
            header: format.sleepCardHeader(
                runningSince: model.runningSleepStartedAt, awakeSince: model.awakeSince, now: now),
            track: SleepTrack.make(
                store.sleepPrediction, runningSince: model.runningSleepStartedAt, awakeSince: model.awakeSince,
                now: now),
            stats: format.sleepCardStats(
                model, preferences: store.preferences, now: now, nightWindow: store.nightWindow,
                predicted: store.sleepPrediction?.state),
            asleep: asleep, action: action, format: format
        ) {
            switch action {
            case .openSleepPlan: showingSleepPlan = true
            case .openRunningSleep: open(.sleep)
            case .none: break
            }
        }
        // A press doesn't outlive the baby it was on.
        .id(store.selectedBabyId)
    }

    private func failure(_ error: FlowError) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ErrorText(error: error)
            Button("Try again") { Task { await store.start() } }
                .buttonStyle(TextActionStyle())
                .accessibilityIdentifier("retryButton")
        }
        .padding(.vertical, 12)
    }
}

/// The timeline's header: the day on the left, `‹ ›` on the right; forward is disabled on today.
private struct DaySwitcher: View {
    let store: TodayStore
    @State private var pickingDate = false
    @Environment(\.palette) private var palette
    let format: TodayFormat
    /// The calendar's date.
    let today: String

    var body: some View {
        HStack(spacing: 4) {
            Text(verbatim: format.dayLabel(store.selectedDate, current: store.currentDay, today: today))
                .font(Theme.Fonts.cardTitle)
                .foregroundStyle(palette.textPrimary)
                .accessibilityIdentifier("dayLabel")
            Button {
                pickingDate = true
            } label: {
                Image(systemName: "calendar")
                    .font(Theme.Fonts.tileValue)
                    .foregroundStyle(palette.textSecondary)
                    .frame(width: 36, height: 30)
                    .contentShape(.rect)
            }
            .accessibilityLabel(Text("Choose a day"))
            .accessibilityIdentifier("calendarButton")
            .popover(isPresented: $pickingDate) { calendar }
            Spacer()
            Button {
                Task { await store.showPreviousDay() }
            } label: {
                chevron("chevron.left", disabled: false)
            }
            .accessibilityLabel(Text("Previous day"))
            .accessibilityIdentifier("previousDayButton")
            Button {
                Task { await store.showNextDay() }
            } label: {
                chevron("chevron.right", disabled: store.followsToday)
            }
            .disabled(store.followsToday)
            .accessibilityLabel(Text("Next day"))
            .accessibilityIdentifier("nextDayButton")
        }
        .padding(.top, 2)
    }

    /// Birth date…the current day, tomorrow's date during the evening; a pick loads that day and closes the popover.
    private var calendar: some View {
        let zone = AppTimeZone.current
        let start = store.selectedBaby.flatMap { try? AppTimeZone.dayRange($0.birthDate).0 } ?? .distantPast
        let end = (try? AppTimeZone.dayRange(store.currentDay.date).0) ?? Date()
        let selection = Binding(
            get: { (try? AppTimeZone.dayRange(store.selectedDate).0) ?? end },
            set: { picked in
                pickingDate = false
                let day = AppTimeZone.appDateString(at: picked)
                Task { await store.showDate(day) }
            })
        return DatePicker("Choose a day", selection: selection, in: start...end, displayedComponents: .date)
            .datePickerStyle(.graphical)
            .labelsHidden()
            .environment(\.timeZone, zone)
            .tint(palette.isDim ? UltraDim.amber : palette.sage)
            .padding(12)
            .frame(width: 340)
            .presentationCompactAdaptation(.popover)
            .accessibilityIdentifier("dayCalendar")
    }

    private func chevron(_ symbol: String, disabled: Bool) -> some View {
        Image(systemName: symbol)
            .font(.body.weight(.semibold))
            .foregroundStyle(disabled ? palette.textDisabled : palette.textSecondary)
            .frame(width: 36, height: 30)
            .contentShape(.rect)
    }
}

/// Today's development entry on one line (PWA `DevelopmentCard.svelte`): the week note and, when a
/// leap qualifies, its timing; it truncates rather than wraps. Tapping opens Development.
private struct DevelopmentLine: View {
    let content: DevelopmentCardContent
    @Environment(\.palette) private var palette
    let format: DevelopmentFormat

    var body: some View {
        NavigationLink(value: TodayDestination.development) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(Theme.Fonts.rowTime)
                    .foregroundStyle(palette.sage)
                if let note = content.note {
                    Text(verbatim: "\(format.noteLabel(note.note)) · \(format.noteName(note.note))")
                        .font(Theme.Fonts.tileValue)
                        .foregroundStyle(palette.textPrimary)
                        .layoutPriority(1)
                }
                if let leap = content.leap {
                    Text(
                        verbatim:
                            "\(content.note == nil ? "" : "· ")\(format.leapNumbered(leap.number)) · \(format.leapTiming(daysUntilStart: leap.daysUntilStart))"
                    )
                    .font(Theme.Fonts.row)
                    .foregroundStyle(palette.textSecondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.textTertiary)
                    .accessibilityHidden(true)
            }
            .lineLimit(1)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(palette.surfaceAlt, in: .rect(cornerRadius: Theme.Radius.card))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text(verbatim: format.t("development.blockAria")))
        .accessibilityIdentifier("developmentCard")
    }
}
