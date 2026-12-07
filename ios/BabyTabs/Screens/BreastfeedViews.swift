import SwiftUI

// The breastfeed flow (PWA `BreastStartButtons.svelte`, `routes/log/feed/breastfeed/+page.svelte`).

/// The suggestion banner and the two start buttons on Feed: the suggested side first, in sage.
struct BreastStartButtons: View {
    let model: BreastStartModel
    let format: TodayFormat
    let online: Bool

    var body: some View {
        VStack(spacing: 12) {
            if model.showsSuggestion {
                let side = Text(verbatim: format.sideLabel(model.suggested))
                    .font(Theme.Fonts.secondary.weight(.heavy))
                    .foregroundStyle(Theme.Colors.textPrimary)
                Text("Suggested start: \(side)")
                    .font(Theme.Fonts.secondary)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .background(Theme.Colors.sageTintBg, in: .rect(cornerRadius: 18))
                    .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Theme.Colors.sageTintBorder, lineWidth: 1))
                    .accessibilityIdentifier("suggestionBanner")
            }
            ForEach(Array(model.order.enumerated()), id: \.element) { index, side in
                let primary = index == 0
                Button { Task { await model.start(side) } } label: {
                    Text(verbatim: format.startSide(side))
                        .font(primary ? Theme.Fonts.cardTitle.weight(.heavy) : Theme.Fonts.cardTitle)
                        .foregroundStyle(primary ? Theme.Colors.sageTextOn : Theme.Colors.textPrimary)
                        .opacity(model.starting == side ? 0 : 1)
                        .overlay {
                            if model.starting == side {
                                ProgressView().tint(primary ? Theme.Colors.sageTextOn : Theme.Colors.textPrimary)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(20)
                        .background(primary ? Theme.Colors.sage : Theme.Colors.surface, in: .rect(cornerRadius: 20))
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(model.starting != nil || model.opensRunning || !online)
                .opacity(model.starting != nil || model.opensRunning || !online ? 0.5 : 1)
                .accessibilityIdentifier(side == .left ? "startLeftButton" : "startRightButton")
            }
        }
    }
}

/// Opened from Feed after a start, the Feed tile, the feed hero and the running timeline row.
struct BreastfeedView: View {
    let store: TodayStore
    let format: TodayFormat
    let backToToday: () -> Void

    @State private var model: BreastfeedModel
    @State private var now = Date()
    @Environment(\.scenePhase) private var scenePhase

    init(store: TodayStore, format: TodayFormat, backToToday: @escaping () -> Void) {
        self.store = store
        self.format = format
        self.backToToday = backToToday
        _model = State(initialValue: BreastfeedModel(store: store))
    }

    var body: some View {
        Group {
            switch model.phase {
            case .loading:
                ProgressView().tint(Theme.Colors.sage).frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.Colors.bg)
            case .running(let session):
                running(session)
            case .saved(let saved):
                SavedConfirmationView(
                    title: "Feed logged",
                    subtitle: format.savedBreastfeed(durationMinutes: saved.durationMinutes, leftMinutes: saved.leftMinutes, rightMinutes: saved.rightMinutes),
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
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await model.reload() } }
        }
    }

    private func running(_ session: BreastSession) -> some View {
        let totals = BreastfeedRules.totals(session, now: now)
        let side = session.currentSide ?? .left
        let busy = model.pending != nil || !store.isOnline
        return VStack(spacing: 16) {
            ScreenHeader(title: "Breastfeeding", subtitle: Text(verbatim: format.breastfeedTotal(minutes: totals.total)))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("breastfeedHeader")
            currentSideCard(session, side: side, totals: totals)
            sessionCard(totals)
            Spacer()
            ErrorText(error: model.error)
            if session.isPaused {
                actionButton("Resume", action: .session(.resume), id: "resumeButton") { await model.perform(.resume) }
            } else {
                actionButton("Pause", action: .session(.pause), id: "pauseButton") { await model.perform(.pause) }
            }
            HStack(spacing: 10) {
                if !session.isPaused {
                    Button { Task { await model.perform(.switch) } } label: {
                        Text(verbatim: format.switchTo(side == .left ? .right : .left))
                            .opacity(model.pending == .session(.switch) ? 0 : 1)
                            .overlay { if model.pending == .session(.switch) { ProgressView().tint(Theme.Colors.textPrimary) } }
                            .font(Theme.Fonts.button)
                            .foregroundStyle(Theme.Colors.textPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(Theme.Colors.surfaceAlt, in: .capsule)
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .disabled(busy)
                    .opacity(busy ? 0.6 : 1)
                    .accessibilityIdentifier("switchSideButton")
                }
                actionButton("Finish", action: .finish, id: "finishButton") { await model.finish() }
            }
        }
        .screenLayout()
    }

    private func actionButton(_ title: LocalizedStringKey, action: BreastfeedModel.Action, id: String, perform: @escaping () async -> Void) -> some View {
        Button { Task { await perform() } } label: { PendingLabel(title: title, pending: model.pending == action) }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(model.pending != nil || !store.isOnline)
            .accessibilityIdentifier(id)
    }

    /// Running: the open segment's timer. Paused: no segment ticks, so the side's banked minutes show
    /// instead, on the peach tint.
    private func currentSideCard(_ session: BreastSession, side: BreastSide, totals: BreastfeedRules.Totals) -> some View {
        let value = session.isPaused
            ? format.duration(Double(side == .left ? totals.left : totals.right) * 60)
            : format.timer(BreastfeedRules.currentSideElapsed(session, now: now))
        return VStack(spacing: 6) {
            Text(session.isPaused ? "Paused" : "Current side")
                .font(Theme.Fonts.caption)
                .foregroundStyle(session.isPaused ? Theme.Colors.peach : Theme.Colors.textSecondary)
                .accessibilityIdentifier("currentSideLabel")
            Text(verbatim: "\(format.sideLabel(side)) · \(value)")
                .font(.custom(Theme.fontFamily, size: 30, relativeTo: .largeTitle).weight(.heavy))
                .monospacedDigit()
                .foregroundStyle(Theme.Colors.textPrimary)
                .accessibilityIdentifier("currentSideValue")
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .background(session.isPaused ? Theme.Colors.peachTintBg : Theme.Colors.surface, in: .rect(cornerRadius: Theme.Radius.card))
        .overlay {
            if session.isPaused {
                RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(Theme.Colors.peachTintBorder, lineWidth: 1)
            }
        }
    }

    /// Both sides, the larger first (`sortedBreastSides`; a tie goes to the left).
    private func sessionCard(_ totals: BreastfeedRules.Totals) -> some View {
        let sides: [(BreastSide, Int)] = totals.left >= totals.right
            ? [(.left, totals.left), (.right, totals.right)]
            : [(.right, totals.right), (.left, totals.left)]
        return VStack(alignment: .leading, spacing: 8) {
            Text("This session")
                .font(Theme.Fonts.micro)
                .textCase(.uppercase)
                .foregroundStyle(Theme.Colors.textTertiary)
            ForEach(sides, id: \.0) { side, minutes in
                HStack {
                    Text(verbatim: format.sideLabel(side))
                    Spacer()
                    Text(verbatim: format.duration(Double(minutes) * 60))
                }
                .font(Theme.Fonts.row)
                .foregroundStyle(Theme.Colors.textPrimary)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("sessionRow-\(side.rawValue)")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Colors.surfaceAlt, in: .rect(cornerRadius: 18))
    }
}
