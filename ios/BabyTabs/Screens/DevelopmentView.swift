import SwiftUI

/// The Development screen (PWA `routes/development/+page.svelte`): the selected baby's week notes
/// and leaps as one timeline — Now, Coming up, Earlier — with the leap marks.
struct DevelopmentView: View {
    @State private var store: DevelopmentStore
    let format: DevelopmentFormat
    let addDueDate: () -> Void

    init(session: AppSession, babyId: UUID, format: DevelopmentFormat, addDueDate: @escaping () -> Void) {
        _store = State(initialValue: DevelopmentStore(session: session, babyId: babyId))
        self.format = format
        self.addDueDate = addDueDate
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ScreenHeader(title: "Development")
                switch store.content {
                case .loading:
                    ProgressView().tint(Theme.Colors.sage).frame(maxWidth: .infinity).padding(.top, 40)
                case .failed(let error):
                    ErrorText(error: error)
                case .loaded:
                    if let baby = store.baby, let overview = store.overview {
                        content(baby, overview)
                    }
                }
            }
            .padding(.horizontal, Theme.Spacing.screenHorizontal)
            .padding(.top, 24)
            .padding(.bottom, 40)
        }
        .background(Theme.Colors.bg)
        // Again on every return: Edit baby may have added the due date the timeline counts from.
        .onAppear { Task { await store.load() } }
    }

    @ViewBuilder
    private func content(_ baby: Baby, _ overview: DevelopmentOverview) -> some View {
        Text(verbatim: format.t("development.overview.disclaimer"))
            .font(Theme.Fonts.caption)
            .foregroundStyle(Theme.Colors.textSecondary)
            .accessibilityIdentifier("developmentDisclaimer")

        // Without a due date the timeline is knowingly approximate for a baby born early: say so
        // and offer the fix.
        if baby.dueDate == nil {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: format.t("leaps.overview.birthDateFallback"))
                    .font(Theme.Fonts.secondary)
                    .foregroundStyle(Theme.Colors.textSecondary)
                Button(format.t("leaps.overview.addDueDate"), action: addDueDate)
                    .buttonStyle(TextActionStyle())
                    .accessibilityIdentifier("developmentAddDueDateButton")
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.Colors.surfaceAlt, in: .rect(cornerRadius: Theme.Radius.field))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("birthDateFallback")
        }

        if store.markFailed {
            Text(verbatim: format.t("leaps.actions.saveError"))
                .font(Theme.Fonts.secondary)
                .foregroundStyle(Theme.Colors.danger)
                .accessibilityIdentifier("markError")
        }

        if overview.allDone {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: format.t("development.overview.allDoneTitle"))
                    .font(Theme.Fonts.cardTitle)
                    .foregroundStyle(Theme.Colors.textPrimary)
                Text(verbatim: format.t("development.overview.allDoneSubtitle"))
                    .font(Theme.Fonts.secondary)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.Colors.surface, in: .rect(cornerRadius: Theme.Radius.card))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("allDone")
        }

        if overview.current != nil || !overview.running.isEmpty {
            section("development.overview.now", id: "nowSection")
            if let current = overview.current {
                noteCard(current)
            }
            ForEach(overview.running, id: \.number) { leapCard($0) }
        }

        if !overview.upcoming.isEmpty {
            section("development.overview.upcoming", id: "upcomingSection")
            ForEach(overview.upcoming, id: \.id) { row($0) }
        }

        if !overview.past.isEmpty {
            section("development.overview.past", id: "pastSection")
            ForEach(overview.past, id: \.id) { row($0) }
        }

        // The sources set the key ages; the weeks between are this app's own reading.
        Text(verbatim: "\(format.t("development.overview.sourceNote")) \(format.t("development.overview.sourceOwnWords"))")
            .font(Theme.Fonts.caption)
            .foregroundStyle(Theme.Colors.textTertiary)
            .padding(.top, 8)
            .accessibilityIdentifier("sourceNote")
    }

    private func section(_ key: String, id: String) -> some View {
        Text(verbatim: format.t(key))
            .font(Theme.Fonts.micro)
            .textCase(.uppercase)
            .foregroundStyle(Theme.Colors.textTertiary)
            .padding(.top, 10)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier(id)
    }

    @ViewBuilder
    private func row(_ row: DevelopmentRow) -> some View {
        switch row {
        case .note(let state): noteLine(state)
        case .leap(let state): leapCard(state)
        }
    }

    private func noteCard(_ state: NoteState) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            kicker(format.noteLabel(state.note))
            Text(verbatim: format.noteName(state.note))
                .font(Theme.Fonts.cardTitle)
                .foregroundStyle(Theme.Colors.textPrimary)
            Text(verbatim: format.noteBody(state.note))
                .font(Theme.Fonts.secondary)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Colors.surface, in: .rect(cornerRadius: Theme.Radius.card))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("currentNote-\(state.note.key)")
    }

    /// One line, not a card: 52 notes in full would bury the leaps and the one current entry.
    private func noteLine(_ state: NoteState) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(verbatim: format.noteLabel(state.note))
                .font(Theme.Fonts.micro)
                .textCase(.uppercase)
                .foregroundStyle(Theme.Colors.sage)
            Text(verbatim: format.noteName(state.note))
                .font(Theme.Fonts.secondary)
                .foregroundStyle(Theme.Colors.textPrimary)
                .lineLimit(1)
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("noteRow-\(state.note.key)")
    }

    private func leapCard(_ leap: LeapState) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                kicker(format.leapNumbered(leap.number))
                Spacer()
                Text(verbatim: format.status(leap.status))
                    .font(Theme.Fonts.micro)
                    .foregroundStyle(leap.status == .ongoing || leap.status == .inProgress ? Theme.Colors.sage : Theme.Colors.textTertiary)
                    .accessibilityIdentifier("leapStatus-\(leap.number)")
            }
            Text(verbatim: format.leapName(leap.number))
                .font(Theme.Fonts.cardTitle)
                .foregroundStyle(Theme.Colors.textPrimary)
            Text(verbatim: format.range(leap))
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
                .accessibilityIdentifier("leapRange-\(leap.number)")
            Text(verbatim: format.leapDescription(leap.number))
                .font(Theme.Fonts.secondary)
                .foregroundStyle(Theme.Colors.textSecondary)
            // Collapsed by default: ten leaps of full text would be a wall (spec A3).
            DisclosureGroup {
                Text(verbatim: format.leapDetail(leap.number))
                    .font(Theme.Fonts.secondary)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
            } label: {
                Text(verbatim: format.t("leaps.overview.readMore"))
                    .font(Theme.Fonts.secondary)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            .tint(Theme.Colors.textSecondary)
            if let name = store.markedByName(leap.number) {
                Text(verbatim: format.markedBy(name))
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .accessibilityIdentifier("leapMarkedBy-\(leap.number)")
            }
            Button(format.action(for: leap.status)) { Task { await store.cycle(leap) } }
                .buttonStyle(TextActionStyle())
                .disabled(store.pendingLeap != nil)
                .accessibilityIdentifier("leapAction-\(leap.number)")
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Colors.surface, in: .rect(cornerRadius: Theme.Radius.card))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("leapCard-\(leap.number)")
    }

    private func kicker(_ text: String) -> some View {
        Text(verbatim: text)
            .font(Theme.Fonts.micro)
            .textCase(.uppercase)
            .foregroundStyle(Theme.Colors.sage)
    }
}
