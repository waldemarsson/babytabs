import BabyTabsCore
import SwiftUI

/// The Development screen (SWF-184): this week first, then what comes next and what has been. The
/// selected baby's notes and leaps are one timeline, and the leaps carry the caregivers' marks.
struct DevelopmentView: View {
    @Environment(\.palette) private var palette
    @State private var store: DevelopmentStore
    @State private var showsAll = false
    /// The leaps outside Now whose row is open.
    @State private var openLeaps: Set<Int> = []
    let format: DevelopmentFormat

    init(session: AppSession, babyId: UUID, format: DevelopmentFormat) {
        _store = State(initialValue: DevelopmentStore(session: session, babyId: babyId, clock: AppClock.now))
        self.format = format
    }

    var body: some View {
        GroupedList {
            switch store.content {
            case .loading:
                ProgressView().tint(palette.sage).frame(maxWidth: .infinity).padding(.top, 40).clearRow()
            case .failed(let error):
                ErrorText(error: error).clearRow()
            case .loaded:
                if let baby = store.baby, let overview = store.overview {
                    content(baby, overview)
                }
            }
        }
        .paletteNavigationTitle(Text("Development"))
        // Again on every return: Edit baby may have added the due date the timeline counts from.
        .onAppear { Task { await store.load() } }
        .onChange(of: store.session.syncGeneration) { Task { await store.load() } }
    }

    @ViewBuilder
    private func content(_ baby: Baby, _ overview: DevelopmentOverview) -> some View {
        if overview.allDone {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: format.t("development.overview.allDoneTitle"))
                        .font(Theme.Fonts.cardTitle)
                        .foregroundStyle(palette.textPrimary)
                    Text(verbatim: format.t("development.overview.allDoneSubtitle"))
                        .font(Theme.Fonts.secondary)
                        .foregroundStyle(palette.textSecondary)
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("allDone")
            }
        }

        if overview.current != nil || !overview.running.isEmpty {
            Section {
                if let current = overview.current {
                    noteCard(current)
                }
                ForEach(overview.running, id: \.number) { leapCard($0) }
            } header: {
                header(format.nowHeading(overview.current?.note), id: "nowSection")
            }
        }

        if !overview.upcoming.isEmpty {
            let rows = overview.comingUp(showsAll: showsAll)
            Section {
                ForEach(rows, id: \.id) { row($0) }
                if rows.count < overview.upcoming.count {
                    Button(format.t("development.overview.showAll")) { showsAll = true }
                        .foregroundStyle(palette.sage)
                        .accessibilityIdentifier("showAllButton")
                }
            } header: {
                header(format.t("development.overview.upcoming"), id: "upcomingSection")
            }
        }

        // Without a due date the weeks are knowingly approximate for a baby born early: offer the fix.
        if baby.dueDate == nil {
            Section {
                NavigationLink(value: TodayDestination.editBaby(baby.id)) {
                    SettingLabel(
                        title: Text(verbatim: format.t("leaps.overview.addDueDate")).font(Theme.Fonts.body),
                        detail: Text(verbatim: format.t("development.overview.dueDateHint")))
                }
                .accessibilityIdentifier("developmentAddDueDateButton")
            }
        }

        // The sources set the key ages; the weeks between are this app's own reading.
        Section {
            ForEach(overview.past, id: \.id) { row($0) }
        } header: {
            if !overview.past.isEmpty {
                header(format.t("development.overview.past"), id: "pastSection")
            }
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: format.t("development.overview.disclaimer"))
                    .accessibilityIdentifier("developmentDisclaimer")
                Text(
                    verbatim:
                        "\(format.t("development.overview.sourceNote")) \(format.t("development.overview.sourceOwnWords"))"
                )
                .accessibilityIdentifier("sourceNote")
            }
            .foregroundStyle(palette.textSecondary)
        }
    }

    private func header(_ title: String, id: String) -> some View {
        Text(verbatim: title)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier(id)
    }

    @ViewBuilder
    private func row(_ row: DevelopmentRow) -> some View {
        switch row {
        case .note(let state):
            line(format.noteName(state.note), detail: format.noteLabel(state.note))
                .accessibilityIdentifier("noteRow-\(state.note.key)")
        case .leap(let state): leapRow(state)
        }
    }

    /// One line, not a card: 52 notes in full would bury the leaps and the one current entry.
    private func line(_ title: String, detail: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(verbatim: title)
                .font(Theme.Fonts.body)
                .foregroundStyle(palette.textPrimary)
            Spacer(minLength: 0)
            Text(verbatim: detail)
                .font(Theme.Fonts.row)
                .foregroundStyle(palette.textSecondary)
                .layoutPriority(1)
        }
        .accessibilityElement(children: .combine)
    }

    private func noteCard(_ state: NoteState) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: format.noteName(state.note))
                .font(Theme.Fonts.hero)
            Text(verbatim: format.noteBody(state.note))
                .font(Theme.Fonts.row)
        }
        .foregroundStyle(palette.textPrimary)
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("currentNote-\(state.note.key)")
    }

    /// A leap outside Now: one row in the timeline that opens the rest of its card under it.
    private func leapRow(_ leap: LeapState) -> some View {
        DisclosureGroup(
            isExpanded: Binding(
                get: { openLeaps.contains(leap.number) },
                set: { if $0 { openLeaps.insert(leap.number) } else { openLeaps.remove(leap.number) } })
        ) {
            leapDetails(leap)
        } label: {
            line(
                "\(format.leapNumbered(leap.number)) · \(format.leapName(leap.number))", detail: format.status(leap)
            )
            .accessibilityIdentifier("leapRow-\(leap.number)")
        }
        .disclosureGroupStyle(PaletteDisclosureStyle())
    }

    /// A leap in Now, always open.
    private func leapCard(_ leap: LeapState) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(verbatim: format.leapNumbered(leap.number))
                    .textCase(.uppercase)
                Spacer()
                Text(verbatim: format.status(leap))
                    .accessibilityIdentifier("leapStatus-\(leap.number)")
            }
            .font(Theme.Fonts.micro)
            .foregroundStyle(palette.sage)
            Text(verbatim: format.leapName(leap.number))
                .font(Theme.Fonts.cardTitle)
                .foregroundStyle(palette.textPrimary)
            leapDetails(leap)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("leapCard-\(leap.number)")
    }

    private func leapDetails(_ leap: LeapState) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: format.range(leap))
                .font(Theme.Fonts.caption)
                .foregroundStyle(palette.textSecondary)
                .accessibilityIdentifier("leapRange-\(leap.number)")
            Text(verbatim: format.leapDescription(leap.number))
                .font(Theme.Fonts.secondary)
                .foregroundStyle(palette.textSecondary)
            // Collapsed by default: ten leaps of full text would be a wall (spec A3).
            DisclosureGroup {
                Text(verbatim: format.leapDetail(leap.number))
                    .font(Theme.Fonts.secondary)
                    .foregroundStyle(palette.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("leapDetail-\(leap.number)")
            } label: {
                Text(verbatim: format.t("leaps.overview.readMore"))
                    .font(Theme.Fonts.secondary)
                    .foregroundStyle(palette.textSecondary)
                    .accessibilityIdentifier("leapReadMore-\(leap.number)")
            }
            .disclosureGroupStyle(PaletteDisclosureStyle())
            if let name = store.markedByName(leap.number) {
                Text(verbatim: format.markedBy(name))
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(palette.textTertiary)
                    .accessibilityIdentifier("leapMarkedBy-\(leap.number)")
            }
            Button(format.action(for: leap.status)) { Task { await store.cycle(leap) } }
                // Borderless: the action takes the tap, not the whole row.
                .buttonStyle(.borderless)
                .font(Theme.Fonts.secondary.weight(.semibold))
                .foregroundStyle(palette.sage)
                .padding(.top, 2)
                .disabled(store.pendingLeap != nil)
                .accessibilityIdentifier("leapAction-\(leap.number)")
            if store.failedLeap == leap.number {
                Text(verbatim: format.t("leaps.actions.saveError"))
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(palette.danger)
                    .accessibilityIdentifier("markError-\(leap.number)")
            }
        }
    }
}

/// The system's disclosure group draws its arrow white whatever the tint, also in Ultra-Dim. This one
/// follows the palette, and opens inside its own list row.
private struct PaletteDisclosureStyle: DisclosureGroupStyle {
    @Environment(\.palette) private var palette

    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                configuration.isExpanded.toggle()
            } label: {
                HStack(spacing: 8) {
                    configuration.label
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.textSecondary)
                        .rotationEffect(.degrees(configuration.isExpanded ? 90 : 0))
                }
                .contentShape(.rect)
            }
            // Borderless: "Read more" and the leap's action share the row and take only their own taps.
            .buttonStyle(.borderless)
            // Read out as expanded or collapsed, like the system's.
            .accessibilityRepresentation {
                DisclosureGroup(isExpanded: configuration.$isExpanded) {
                } label: {
                    configuration.label
                }
                .disclosureGroupStyle(.automatic)
            }
            if configuration.isExpanded { configuration.content }
        }
    }
}
