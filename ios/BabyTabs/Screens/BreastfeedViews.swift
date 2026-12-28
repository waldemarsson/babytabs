import BabyTabsCore
import SwiftUI

// The breastfeed flow (PWA `BreastStartButtons.svelte`, `routes/log/feed/breastfeed/+page.svelte`).

/// The two start buttons on Feed: the suggested side first, filled, with the reason. They keep their place
/// and height while the suggestion loads.
struct BreastStartButtons: View {
    @Environment(\.palette) private var palette
    let model: LogFeedModel
    let format: TodayFormat

    var body: some View {
        if model.loaded {
            startButtons
        } else {
            startButtons.hidden().overlay { ProgressView().tint(palette.tint(.breastfeed)) }
        }
    }

    private var startButtons: some View {
        HStack(spacing: 8) {
            ForEach(Array(model.order.enumerated()), id: \.element) { index, side in
                startButton(side, primary: index == 0)
            }
        }
        .disabled(model.isBusy)
        .opacity(model.isBusy ? 0.5 : 1)
    }

    private func startButton(_ side: BreastSide, primary: Bool) -> some View {
        Button {
            Task { await model.start(side) }
        } label: {
            ZStack {
                // The height with a reason, whether there is one or not.
                label(side, reason: " ").hidden()
                label(side, reason: primary ? model.suggestion.map(format.suggestionReason) : nil)
                    .opacity(model.starting == side ? 0 : 1)
            }
            .foregroundStyle(primary ? palette.bg : palette.textPrimary)
            .overlay {
                if model.starting == side { ProgressView().tint(primary ? palette.bg : palette.textPrimary) }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 8)
            .padding(.vertical, 12)
            .background(
                primary ? palette.tint(.breastfeed) : palette.surface, in: .rect(cornerRadius: Theme.Radius.card)
            )
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(side == .left ? "startLeftButton" : "startRightButton")
    }

    private func label(_ side: BreastSide, reason: String?) -> some View {
        VStack(spacing: 1) {
            Text(verbatim: format.startSide(side)).font(Theme.Fonts.cardTitle)
            if let reason { Text(verbatim: reason).font(Theme.Fonts.caption) }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

/// The running session's drawer, from a start in the feed sheet, the bar and the LIVE row: a tile per side
/// (the feeding one with its timer; tap the other to switch), Pause/Resume and Finish, and a bottle.
/// Closing it leaves the session running.
struct BreastfeedView: View {
    @Environment(\.palette) private var palette
    let store: TodayStore
    let format: TodayFormat
    /// Swaps to the bottle; `nil` when feeds aren't tracked.
    let logBottle: (() -> Void)?

    @State private var model: BreastfeedModel
    @State private var now = Date()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss

    /// A test passes its own `model` to read what the drawer shows.
    init(store: TodayStore, format: TodayFormat, logBottle: (() -> Void)?, model: BreastfeedModel? = nil) {
        self.store = store
        self.format = format
        self.logBottle = logBottle
        _model = State(initialValue: model ?? BreastfeedModel(store: store))
    }

    private var tint: Color { palette.tint(.breastfeed) }

    var body: some View {
        Group {
            switch model.phase {
            case .loading:
                ProgressView().tint(tint).frame(maxWidth: .infinity).padding(.vertical, 40)
            case .running(let session):
                running(session)
            case .saved(let saved):
                SavedConfirmationView(
                    title: Text("Feed logged"),
                    subtitle: format.savedBreastfeed(
                        durationMinutes: saved.durationMinutes, leftMinutes: saved.leftMinutes,
                        rightMinutes: saved.rightMinutes),
                    tint: tint,
                    backToToday: { dismiss() }
                )
            case .gone:
                // Finished or removed elsewhere.
                Color.clear.frame(height: 1).onAppear { dismiss() }
            }
        }
        .task { await model.load() }
        // The totals show minutes: re-render when the open segment's rounded minute flips, only
        // while it feeds and in front. The seconds tick in `BreastfeedTimerText` alone.
        .task(id: "\(scenePhase == .active)-\(feedingSince?.timeIntervalSince1970 ?? 0)") {
            guard scenePhase == .active, !AppClock.isUITest, let start = feedingSince else { return }
            while true {
                let next = ActiveClockSchedule.nextMinuteFlip(after: Date(), anchor: start)
                do { try await Task.sleep(for: .seconds(next.timeIntervalSinceNow)) } catch { return }
                now = Date()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                now = Date()
                Task { await model.reload() }
            }
        }
        // Another caregiver's changes arrived, or iCloud caught up.
        .onChange(of: store.session.syncGeneration) { Task { await model.reload() } }
    }

    /// The open segment's start while a side feeds; nil while paused or not running.
    private var feedingSince: Date? {
        guard case .running(let session) = model.phase, !session.isPaused else { return nil }
        return session.currentSideStartedAt
    }

    private func running(_ session: BreastSession) -> some View {
        let totals = BreastfeedRules.totals(session, now: now)
        return VStack(spacing: 14) {
            SheetTitle(
                title: Text("Breastfeeding"),
                subtitle: Text(
                    verbatim: format.breastfeedTotal(minutes: totals.total, startedAt: session.startedAt))
            )
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("breastfeedHeader")
            HStack(spacing: 12) {
                sideTile(.left, session: session, minutes: totals.left)
                sideTile(.right, session: session, minutes: totals.right)
            }
            .fixedSize(horizontal: false, vertical: true)
            ErrorText(error: model.error)
            ThirdsRow(spacing: 8) {
                if session.isPaused {
                    actionButton("Resume", action: .session(.resume(nil)), id: "resumeButton", prominent: false) {
                        await model.perform(.resume(nil))
                    }
                } else {
                    actionButton("Pause", action: .session(.pause), id: "pauseButton", prominent: false) {
                        await model.perform(.pause)
                    }
                }
                actionButton("Finish", action: .finish, id: "finishButton", prominent: true) { await model.finish() }
            }
            if let logBottle {
                Button("Log bottle", action: logBottle)
                    .buttonStyle(TextActionStyle(tint: palette.textSecondary))
                    .disabled(model.pending != nil)
                    .accessibilityIdentifier("logBottleButton")
            }
        }
    }

    private func actionButton(
        _ title: LocalizedStringKey, action: BreastfeedModel.Action, id: String, prominent: Bool,
        perform: @escaping () async -> Void
    ) -> some View {
        Button {
            Task { await perform() }
        } label: {
            PendingLabel(
                title: title, pending: model.pending == action,
                tint: prominent ? palette.bg : palette.textPrimary
            )
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .font(Theme.Fonts.button)
            .foregroundStyle(prominent ? palette.bg : palette.textPrimary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(prominent ? tint : palette.surfaceAlt, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .disabled(model.pending != nil)
        .opacity(model.pending != nil && model.pending != action ? 0.6 : 1)
        .accessibilityIdentifier(id)
    }

    /// One side: its minutes this session, and the open segment's timer while it feeds. Tapping the
    /// other side switches; while paused, tapping either side resumes on it.
    @ViewBuilder
    private func sideTile(_ side: BreastSide, session: BreastSession, minutes: Int) -> some View {
        let current = side == (session.currentSide ?? .left)
        let feeding = current && !session.isPaused
        let caption = format.sideTileCaption(running: !session.isPaused, current: current)
        let duration = format.duration(Double(minutes) * 60)
        let label = format.sideTileLabel(side, minutes: minutes, paused: session.isPaused, current: current)
        let content = VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: caption)
                .font(Theme.Fonts.caption)
                .foregroundStyle(feeding ? palette.onFill : current ? tint : palette.textSecondary)
            Text(verbatim: format.sideLabel(side))
                .font(Theme.Fonts.cardTitle)
                .padding(.top, 4)
            Group {
                if feeding {
                    BreastfeedTimerText(session: session, format: format, staticNow: now)
                } else {
                    Text(verbatim: duration)
                }
            }
            .font(Theme.Fonts.screenTitle.weight(.heavy))
            .monospacedDigit()
            if feeding {
                Text(verbatim: duration).font(Theme.Fonts.caption)
            }
        }
        .foregroundStyle(feeding ? palette.onFill : palette.textPrimary)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(14)
        .background(
            feeding ? palette.runningFill(.breastfeed) : palette.surface, in: .rect(cornerRadius: Theme.Radius.card)
        )
        .overlay {
            if current && session.isPaused {
                RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(tint, lineWidth: 2)
            }
        }
        if feeding {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: label))
                .accessibilityIdentifier("sideTile-\(side.rawValue)")
        } else {
            let tap: BreastfeedAction = session.isPaused ? .resume(side) : .switch
            let action = BreastfeedModel.Action.session(tap)
            Button {
                Task { await model.perform(tap) }
            } label: {
                content
                    .overlay(alignment: .topTrailing) {
                        if model.pending == action { ProgressView().tint(palette.textPrimary).padding(12) }
                    }
                    .contentShape(.rect(cornerRadius: Theme.Radius.card))
            }
            .buttonStyle(.plain)
            .disabled(model.pending != nil)
            .opacity(model.pending != nil && model.pending != action ? 0.6 : 1)
            .accessibilityLabel(Text(verbatim: label))
            .accessibilityIdentifier(session.isPaused ? "sideTile-\(side.rawValue)" : "switchSideButton")
        }
    }
}

/// Two views on one row: the first a third of the width, the second the rest.
private struct ThirdsRow: Layout {
    var spacing: CGFloat

    private func widths(_ total: CGFloat) -> (CGFloat, CGFloat) {
        let first = (total - spacing) / 3
        return (first, total - spacing - first)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else { return .zero }
        let width = proposal.replacingUnspecifiedDimensions().width
        let (first, second) = widths(width)
        let height = max(
            subviews[0].sizeThatFits(.init(width: first, height: nil)).height,
            subviews[1].sizeThatFits(.init(width: second, height: nil)).height
        )
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let (first, second) = widths(bounds.width)
        subviews[0].place(at: bounds.origin, proposal: .init(width: first, height: bounds.height))
        subviews[1].place(
            at: CGPoint(x: bounds.minX + first + spacing, y: bounds.minY),
            proposal: .init(width: second, height: bounds.height))
    }
}

/// The feeding side's "05:32", the app's only per-second text: it alone re-renders each second, and
/// only in front. Backgrounded, inactive or under UI tests it shows `staticNow` and schedules nothing.
private struct BreastfeedTimerText: View {
    let session: BreastSession
    let format: TodayFormat
    let staticNow: Date
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        if scenePhase == .active, !AppClock.isUITest, let start = session.currentSideStartedAt {
            // Half a second past each whole second: where the rounded seconds change.
            TimelineView(.periodic(from: start.addingTimeInterval(0.5), by: 1)) { context in
                label(at: context.date)
            }
        } else {
            label(at: staticNow)
        }
    }

    private func label(at now: Date) -> Text {
        Text(verbatim: format.timer(BreastfeedRules.currentSideElapsed(session, now: now)))
    }
}
