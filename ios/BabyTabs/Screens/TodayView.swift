import SwiftUI

/// Where Today's entry points lead.
enum TodayDestination: Hashable {
    case sleep, feed, breastfeed, bottle, diaper, charts, logWeight, development
    case settings, settingsAccount, settingsHousehold, settingsBabies, addBaby, editBaby(UUID)
}

/// The hub (PWA `routes/+page.svelte`, handoff 1a "Stacked Cards"): the selected baby's day, read
/// only. Running sessions, tiles and heroes show on today; a past day shows its summary and
/// timeline.
struct TodayView: View {
    let session: AppSession

    @State private var store: TodayStore
    @State private var settings: SettingsStore
    @State private var now = Date()
    @State private var path: [TodayDestination] = []
    @State private var editing: EventDraft?
    /// The row whose long-press Delete awaits confirmation.
    @State private var confirmingDelete: String?
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase

    init(session: AppSession) {
        self.session = session
        _store = State(initialValue: TodayStore(session: session))
        _settings = State(initialValue: SettingsStore(session: session))
    }

    private var format: TodayFormat {
        TodayFormat(language: locale.language.languageCode?.identifier == "sv" ? "sv" : "en")
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !store.isOnline {
                        OfflineBanner()
                    }
                    if let baby = store.selectedBaby {
                        header(baby)
                        if let card = store.developmentCard(today: AppTimeZone.appDateString(at: now)) {
                            DevelopmentCard(content: card, format: DevelopmentFormat(language: format.language))
                        }
                        if store.followsToday, case .loaded(let model) = store.content {
                            heroes(model, baby: baby)
                            TileGrid(
                                kinds: tileKinds(model), model: model, format: format, now: now, vitaminDLate: vitaminDLate(model),
                                pendingTile: store.pendingTile,
                                sleepDisabled: store.sleepTileDisabled,
                                vitaminDDisabled: store.vitaminDTileDisabled,
                                onSleep: { Task { await store.toggleSleep() } },
                                onVitaminD: { Task { await store.logVitaminD() } }
                            )
                            ErrorText(error: store.tileError)
                        }
                        DaySwitcher(store: store, format: format, today: AppTimeZone.appDateString(at: now))
                        dayContent
                    } else if case .failed(let error) = store.content {
                        failure(error)
                    } else {
                        ProgressView().tint(Theme.Colors.sage).frame(maxWidth: .infinity).padding(.top, 80)
                    }
                }
                .padding(.horizontal, Theme.Spacing.screenHorizontal)
                .padding(.top, 24)
                .padding(.bottom, 40)
            }
            .refreshable {
                await store.refresh()
                await store.loadDevelopment()
            }
            .background(Theme.Colors.bg)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: TodayDestination.self) { destination in
                switch destination {
                case .sleep: RunningSleepView(store: store, format: format, backToToday: backToToday)
                case .feed: FeedView(store: store, format: format) { path = [.breastfeed] }
                case .breastfeed: BreastfeedView(store: store, format: format, backToToday: backToToday)
                case .bottle: BottleView(store: store, format: format, backToToday: backToToday)
                case .diaper: DiaperView(store: store, format: format, backToToday: backToToday)
                case .charts:
                    if let baby = store.selectedBaby {
                        ChartsView(store: store, format: format, baby: baby) { path.append(.logWeight) }
                    }
                case .logWeight:
                    if let baby = store.selectedBaby {
                        LogWeightView(store: store, format: format, baby: baby) { path = [.charts] }
                    }
                case .development:
                    if let baby = store.selectedBaby {
                        DevelopmentView(session: session, babyId: baby.id, format: DevelopmentFormat(language: format.language)) {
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
        }
        .sheet(item: $editing) { draft in
            EditEventSheet(store: store, draft: draft, format: format)
        }
        .deleteConfirmation(isPresented: Binding(get: { confirmingDelete != nil }, set: { if !$0 { confirmingDelete = nil } })) {
            guard let id = confirmingDelete else { return }
            Task { await store.deleteEvent(id: id) }
        }
        .onChange(of: path) { old, new in
            // Back from Settings (spec D1): preferences, babies and names changed there show at once.
            if old.contains(.settings), !new.contains(.settings) {
                Task {
                    await store.refresh()
                    await store.loadDevelopment()
                }
            }
            // Back from Development: its mark changes and a due date added there move the card.
            if old.contains(.development), !new.contains(.development) {
                Task { await store.loadDevelopment() }
            }
        }
        .task { await store.start() }
        // The card's due date and marks, again whenever the baby or the tracking switch changes.
        .task(id: "\(store.selectedBabyId?.uuidString ?? "")-\(store.preferences?.trackDevelopment == true)") {
            await store.loadDevelopment()
        }
        .task {
            // Elapsed times come from server timestamps; this only re-renders them.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                now = Date()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await store.refreshIfStale() } }
        }
    }

    private func backToToday() {
        path.removeAll()
    }

    // MARK: Header

    private func header(_ baby: Baby) -> some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: format.greeting(now))
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    babyName(baby)
                    Text(verbatim: format.babyAge(birthDate: baby.birthDate, now: now))
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .accessibilityIdentifier("babyAge")
                }
            }
            Spacer()
            HStack(spacing: 14) {
                if store.preferences?.trackDevelopment == true {
                    roundLink(.development, symbol: "sparkles", label: "Development")
                }
                roundLink(.charts, symbol: "chart.line.uptrend.xyaxis", label: "Charts")
                NavigationLink(value: TodayDestination.settings) {
                    Text(verbatim: String(baby.name.prefix(1)).uppercased())
                        .font(Theme.Fonts.body)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .frame(width: 36, height: 36)
                        .background(Theme.Colors.surfaceAlt, in: .circle)
                }
                .accessibilityLabel(Text("Account"))
                .accessibilityIdentifier("accountButton")
            }
        }
    }

    @ViewBuilder
    private func babyName(_ baby: Baby) -> some View {
        let name = Text(verbatim: baby.name)
            .font(Theme.Fonts.hero)
            .foregroundStyle(Theme.Colors.textPrimary)
        if store.babies.count > 1 {
            Menu {
                ForEach(store.babies, id: \.id) { option in
                    Button {
                        Task { await store.selectBaby(option.id) }
                    } label: {
                        if option.id == baby.id {
                            Label { Text(verbatim: option.name) } icon: { Image(systemName: "checkmark") }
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
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
            }
            .accessibilityLabel(Text(verbatim: baby.name))
            .accessibilityHint(Text("Choose baby"))
            .accessibilityIdentifier("babyPicker")
        } else {
            name.accessibilityIdentifier("homeBabyName")
        }
    }

    private func roundLink(_ destination: TodayDestination, symbol: String, label: LocalizedStringKey) -> some View {
        NavigationLink(value: destination) {
            Image(systemName: symbol)
                .font(.system(size: 17))
                .foregroundStyle(Theme.Colors.textSecondary)
                .frame(width: 36, height: 36)
                .background(Theme.Colors.sageTintBg, in: .circle)
        }
        .accessibilityLabel(Text(label))
        .accessibilityIdentifier("roundLink-\(destination)")
    }

    // MARK: Today only

    @ViewBuilder
    private func heroes(_ model: TodayViewModel, baby: Baby) -> some View {
        if let start = model.runningSleepStartedAt {
            HeroCard(
                destination: .sleep,
                symbol: "moon.zzz",
                title: format.sleepingTitle(baby.name),
                subtitle: format.sleepingSubtitle(start, now: now)
            )
            .accessibilityIdentifier("sleepHero")
        }
        if let active = model.activeBreastfeed {
            HeroCard(
                destination: .breastfeed,
                symbol: "circle.circle",
                title: format.feedingTitle(baby.name),
                subtitle: format.feedingSubtitle(active, now: now)
            )
            .accessibilityIdentifier("feedHero")
        }
    }

    private func tileKinds(_ model: TodayViewModel) -> [TrackedKind] {
        TodayRules.enabledTileKinds(store.preferences, running: RunningSessions(sleep: model.runningSleepStartedAt != nil, feed: model.activeBreastfeed != nil))
    }

    private func vitaminDLate(_ model: TodayViewModel) -> Bool {
        TodayRules.isVitaminDLate(model.vitaminD, now: now, loaded: true, preferences: store.preferences)
    }

    // MARK: The selected day

    @ViewBuilder
    private var dayContent: some View {
        switch store.content {
        case .loading:
            ProgressView().tint(Theme.Colors.sage).frame(maxWidth: .infinity).padding(.vertical, 32)
        case .failed(let error):
            failure(error)
        case .loaded(let model):
            loadedDay(model)
        }
    }

    @ViewBuilder
    private func loadedDay(_ model: TodayViewModel) -> some View {
        let layout = TodayRules.toTodayScreenLayout(model, isToday: store.followsToday)
        // Past-day totals never tick: they are computed as of the fetch.
        let totals = TodayRules.buildDailyTotals(model.events, now: store.followsToday ? now : model.fetchedAt, fetchedAt: model.fetchedAt)
        let rows = TodayRules.summaryRowKinds(totals, diaperCounts: model.diaperCounts, preferences: store.preferences)
        if !rows.isEmpty {
            SummaryCard(rows: rows, totals: totals, diaperCounts: model.diaperCounts, format: format)
        }
        if layout.showEmptyCard {
            VStack(spacing: 4) {
                Image(systemName: "moon.zzz")
                    .font(.system(size: 30))
                    .foregroundStyle(Theme.Colors.sage.opacity(0.5))
                    .padding(.bottom, 4)
                Text("Nothing logged yet today")
                    .font(Theme.Fonts.cardTitle)
                    .foregroundStyle(Theme.Colors.textPrimary)
            }
            .frame(maxWidth: .infinity)
            .padding(22)
            .background(Theme.Colors.surface, in: .rect(cornerRadius: 28))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("emptyCard")
        }
        if layout.showEmptyDayLine {
            Text(store.followsToday ? "Nothing logged yet today" : "Nothing logged this day")
                .font(Theme.Fonts.secondary)
                .foregroundStyle(Theme.Colors.textTertiary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .accessibilityIdentifier("emptyDayLine")
        }
        ErrorText(error: store.deleteError)
        if layout.showTimeline {
            TimelineList(
                events: model.events, date: model.date, isToday: store.followsToday, format: format,
                openRunningSleep: { path.append(.sleep) },
                openRunningBreastfeed: { path.append(.breastfeed) },
                openEvent: { id in editing = store.event(id: id).flatMap(EventDraft.init) },
                deleteEvent: { confirmingDelete = $0 }
            )
        }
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

/// `‹  Today, Dec 4  ›`; forward is disabled on today.
private struct DaySwitcher: View {
    let store: TodayStore
    let format: TodayFormat
    let today: String

    var body: some View {
        HStack {
            Button { Task { await store.showPreviousDay() } } label: { chevron("chevron.left") }
                .accessibilityLabel(Text("Previous day"))
                .accessibilityIdentifier("previousDayButton")
            Spacer()
            Text(verbatim: format.dayLabel(store.selectedDate, today: today))
                .font(Theme.Fonts.cardTitle)
                .foregroundStyle(Theme.Colors.textPrimary)
                .accessibilityIdentifier("dayLabel")
            Spacer()
            Button { Task { await store.showNextDay() } } label: { chevron("chevron.right") }
                .disabled(store.followsToday)
                .accessibilityLabel(Text("Next day"))
                .accessibilityIdentifier("nextDayButton")
        }
        .padding(.top, 4)
    }

    private func chevron(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(store.followsToday && symbol == "chevron.right" ? Theme.Colors.textDisabled : Theme.Colors.textSecondary)
            .frame(width: 36, height: 36)
            .background(Theme.Colors.surface, in: .circle)
    }
}

/// Today's one-line development card (PWA `DevelopmentCard.svelte`): the week note, and a second
/// line when a leap qualifies. A headline and a link; the note body is the reason to tap through.
private struct DevelopmentCard: View {
    let content: DevelopmentCardContent
    let format: DevelopmentFormat

    var body: some View {
        NavigationLink(value: TodayDestination.development) {
            VStack(alignment: .leading, spacing: 3) {
                if let note = content.note {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(verbatim: format.noteLabel(note.note))
                            .font(Theme.Fonts.micro)
                            .textCase(.uppercase)
                            .foregroundStyle(Theme.Colors.sage)
                        // Truncates rather than wraps: names are held to `maxNoteNameLength`.
                        Text(verbatim: format.noteName(note.note))
                            .font(Theme.Fonts.secondary.weight(.semibold))
                            .foregroundStyle(Theme.Colors.textPrimary)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        Text(verbatim: "›")
                            .font(Theme.Fonts.secondary)
                            .foregroundStyle(Theme.Colors.textTertiary)
                            .accessibilityHidden(true)
                    }
                }
                if let leap = content.leap {
                    Text(verbatim: "\(format.leapNumbered(leap.number)) · \(format.leapTiming(daysUntilStart: leap.daysUntilStart))")
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.Colors.surfaceAlt, in: .rect(cornerRadius: 18))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text(verbatim: format.t("development.blockAria")))
        .accessibilityIdentifier("developmentCard")
    }
}

private struct HeroCard: View {
    let destination: TodayDestination
    let symbol: String
    let title: String
    let subtitle: String

    var body: some View {
        NavigationLink(value: destination) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 17))
                    .foregroundStyle(Theme.Colors.sage)
                    .frame(width: 40, height: 40)
                    .background(Theme.Colors.sageTintBg, in: .circle)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: title)
                        .font(Theme.Fonts.hero)
                        .foregroundStyle(Theme.Colors.textPrimary)
                    Text(verbatim: subtitle)
                        .font(Theme.Fonts.secondary)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .accessibilityIdentifier("heroSubtitle")
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            .padding(22)
            .background(Theme.Colors.surface, in: .rect(cornerRadius: 28))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
