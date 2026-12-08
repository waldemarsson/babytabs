import SwiftUI

// The breastfeed flow (PWA `BreastStartButtons.svelte`, `routes/log/feed/breastfeed/+page.svelte`).

/// The suggestion banner and the two start buttons on Feed: the suggested side first, filled.
struct BreastStartButtons: View {
    let model: BreastStartModel
    let format: TodayFormat
    let online: Bool

    var body: some View {
        VStack(spacing: 10) {
            if model.showsSuggestion {
                let side = Text(verbatim: format.sideLabel(model.suggested))
                    .font(Theme.Fonts.secondary.weight(.heavy))
                    .foregroundStyle(Theme.Colors.textPrimary)
                Text("Suggested start: \(side)")
                    .font(Theme.Fonts.secondary)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(EventKind.breastfeed.badge, in: .rect(cornerRadius: 14))
                    .accessibilityIdentifier("suggestionBanner")
            }
            HStack(spacing: 10) { startButtons }
        }
    }

    private var startButtons: some View {
        ForEach(Array(model.order.enumerated()), id: \.element) { index, side in
            let primary = index == 0
            Button { Task { await model.start(side) } } label: {
                Text(verbatim: format.startSide(side))
                    .font(primary ? Theme.Fonts.cardTitle.weight(.heavy) : Theme.Fonts.cardTitle)
                    .foregroundStyle(primary ? Theme.Colors.bg : Theme.Colors.textPrimary)
                    .opacity(model.starting == side ? 0 : 1)
                    .overlay {
                        if model.starting == side {
                            ProgressView().tint(primary ? Theme.Colors.bg : Theme.Colors.textPrimary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(16)
                    .background(primary ? EventKind.breastfeed.tint : Theme.Colors.surface, in: .rect(cornerRadius: 16))
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(model.starting != nil || model.opensRunning || !online)
            .opacity(model.starting != nil || model.opensRunning || !online ? 0.5 : 1)
            .accessibilityIdentifier(side == .left ? "startLeftButton" : "startRightButton")
        }
    }
}

/// The running session's drawer, from a start in the feed sheet, the bar, the filled Feed card and
/// the LIVE row: the current side's timer, both sides' minutes, Pause/Resume, Switch and Finish.
/// Closing it leaves the session running.
struct BreastfeedView: View {
    let store: TodayStore
    let format: TodayFormat

    @State private var model: BreastfeedModel
    @State private var now = Date()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss

    init(store: TodayStore, format: TodayFormat) {
        self.store = store
        self.format = format
        _model = State(initialValue: BreastfeedModel(store: store))
    }

    private let tint = EventKind.breastfeed.tint

    var body: some View {
        Group {
            switch model.phase {
            case .loading:
                ProgressView().tint(tint).frame(maxWidth: .infinity).padding(.vertical, 40)
            case .running(let session):
                running(session)
            case .saved(let saved):
                SavedConfirmationView(
                    title: "Feed logged",
                    subtitle: format.savedBreastfeed(durationMinutes: saved.durationMinutes, leftMinutes: saved.leftMinutes, rightMinutes: saved.rightMinutes),
                    tint: tint,
                    backToToday: { dismiss() }
                )
            case .gone:
                // Finished or removed elsewhere.
                Color.clear.frame(height: 1).onAppear { dismiss() }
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
        return VStack(spacing: 14) {
            SheetHeader(kind: .breastfeed, title: "Breastfeeding", subtitle: Text(verbatim: format.breastfeedTotal(minutes: totals.total)))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("breastfeedHeader")
            HStack(spacing: 12) {
                currentSideCard(session, side: side, totals: totals)
                sessionCard(totals)
            }
            .fixedSize(horizontal: false, vertical: true)
            ErrorText(error: model.error)
            HStack(spacing: 8) {
                if session.isPaused {
                    actionButton("Resume", action: .session(.resume), id: "resumeButton", prominent: false) { await model.perform(.resume) }
                } else {
                    actionButton("Pause", action: .session(.pause), id: "pauseButton", prominent: false) { await model.perform(.pause) }
                    Button { Task { await model.perform(.switch) } } label: {
                        Text(verbatim: format.switchTo(side == .left ? .right : .left))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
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
                actionButton("Finish", action: .finish, id: "finishButton", prominent: true) { await model.finish() }
            }
        }
    }

    private func actionButton(_ title: LocalizedStringKey, action: BreastfeedModel.Action, id: String, prominent: Bool, perform: @escaping () async -> Void) -> some View {
        Button { Task { await perform() } } label: {
            PendingLabel(title: title, pending: model.pending == action, tint: prominent ? Theme.Colors.bg : Theme.Colors.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .font(Theme.Fonts.button)
                .foregroundStyle(prominent ? Theme.Colors.bg : Theme.Colors.textPrimary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(prominent ? tint : Theme.Colors.surfaceAlt, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .disabled(model.pending != nil || !store.isOnline)
        .opacity((model.pending != nil && model.pending != action) || !store.isOnline ? 0.6 : 1)
        .accessibilityIdentifier(id)
    }

    /// Running: the open segment's timer. Paused: no segment ticks, so the side's banked minutes show
    /// instead, tinted.
    private func currentSideCard(_ session: BreastSession, side: BreastSide, totals: BreastfeedRules.Totals) -> some View {
        let value = session.isPaused
            ? format.duration(Double(side == .left ? totals.left : totals.right) * 60)
            : format.timer(BreastfeedRules.currentSideElapsed(session, now: now))
        return VStack(spacing: 4) {
            Text(session.isPaused ? "Paused" : "Current side")
                .font(Theme.Fonts.caption)
                .foregroundStyle(session.isPaused ? tint : Theme.Colors.textSecondary)
                .accessibilityIdentifier("currentSideLabel")
            Text(verbatim: "\(format.sideLabel(side)) · \(value)")
                .font(.title2.weight(.heavy))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(Theme.Colors.textPrimary)
                .accessibilityIdentifier("currentSideValue")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 12)
        .padding(.vertical, 14)
        .background(session.isPaused ? EventKind.breastfeed.badge : Theme.Colors.surface, in: .rect(cornerRadius: 18))
        .overlay {
            if session.isPaused {
                RoundedRectangle(cornerRadius: 18).strokeBorder(tint.opacity(0.4), lineWidth: 1)
            }
        }
    }

    /// Both sides, the larger first (`sortedBreastSides`; a tie goes to the left).
    private func sessionCard(_ totals: BreastfeedRules.Totals) -> some View {
        let sides: [(BreastSide, Int)] = totals.left >= totals.right
            ? [(.left, totals.left), (.right, totals.right)]
            : [(.right, totals.right), (.left, totals.left)]
        return VStack(alignment: .leading, spacing: 6) {
            Text("This session")
                .font(Theme.Fonts.micro)
                .textCase(.uppercase)
                .foregroundStyle(Theme.Colors.textTertiary)
            ForEach(sides, id: \.0) { side, minutes in
                HStack {
                    Text(verbatim: format.sideLabel(side))
                    Spacer()
                    Text(verbatim: format.duration(Double(minutes) * 60)).monospacedDigit()
                }
                .font(Theme.Fonts.row)
                .foregroundStyle(Theme.Colors.textPrimary)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("sessionRow-\(side.rawValue)")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Theme.Colors.surfaceAlt, in: .rect(cornerRadius: 18))
    }
}
