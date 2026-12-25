import ActivityKit
import AppIntents
import BabyTabsCore
import SwiftUI
import WidgetKit

/// The running sleep on the Lock Screen, in StandBy, in the Dynamic Island and, through
/// `.supplementalActivityFamilies([.small])`, in a paired Apple Watch's Smart Stack (SWF-73).
/// Layout follows `ios/Mockups/BabyTabsMockups/SleepRefreshLater.swift` (`SRLaterLive`).
struct SleepLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SleepActivityAttributes.self) { context in
            SleepLiveActivityView(context: context)
                .activityBackgroundTint(Theme.Colors.bg)
                .activitySystemActionForegroundColor(Theme.Colors.sleep)
                .widgetURL(context.deepLink)
        } dynamicIsland: { context in
            DynamicIsland {
                // One row under the sensor housing rather than leading/trailing regions: those split the
                // width in half and cut "Elsa · Night" short next to the timer.
                DynamicIslandExpandedRegion(.bottom) {
                    // The sensor housing takes part of the island's 160 pt, so it can't fit the card's button.
                    VStack(spacing: 6) {
                        HStack {
                            Label {
                                Text(context.state.expandedLeadingLabel).lineLimit(1)
                            } icon: {
                                SleepIcon()
                            }
                            .font(.subheadline.weight(.semibold))
                            Spacer(minLength: 8)
                            ElapsedTimer(startedAt: context.state.startedAt)
                                .font(.title3.weight(.bold))
                                .frame(maxWidth: 100, alignment: .trailing)
                        }
                        WakeProgress(state: context.state)
                        StopSleepButton(context: context, height: 36)
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                SleepIcon()
            } compactTrailing: {
                // A timer's text reserves room for its widest value: cap it so the island never stretches.
                ElapsedTimer(startedAt: context.state.startedAt)
                    .frame(maxWidth: 52)
            } minimal: {
                SleepIcon()
            }
            .widgetURL(context.deepLink)
            .keylineTint(Theme.Colors.sleep)
        }
        .supplementalActivityFamilies([.small])
    }
}

extension ActivityViewContext<SleepActivityAttributes> {
    var deepLink: URL? {
        UUID(uuidString: attributes.babyId).map(SleepLiveActivityDeepLink.url(babyId:))
    }
}

/// The Lock Screen and StandBy banner, or the Watch's Smart Stack tile.
struct SleepLiveActivityView: View {
    let context: ActivityViewContext<SleepActivityAttributes>
    @Environment(\.activityFamily) private var family

    var body: some View {
        switch family {
        case .small: WatchSleepView(state: context.state)
        default: lockScreen
        }
    }

    /// iOS cuts the card off at 160 pt.
    private var lockScreen: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                SleepIcon()
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 38, height: 38)
                    .background(Theme.Colors.sleep.opacity(0.18), in: .circle)
                VStack(alignment: .leading, spacing: 0) {
                    Text(context.state.headerTitle).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(context.state.subtitle).font(.caption).foregroundStyle(Theme.Colors.textSecondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                ElapsedTimer(startedAt: context.state.startedAt)
                    .font(.title2.weight(.bold))
                    .frame(maxWidth: 110, alignment: .trailing)
            }
            WakeProgress(state: context.state)
            StopSleepButton(context: context)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }
}

struct SleepIcon: View {
    var body: some View {
        Image(systemName: "moon.zzz.fill").foregroundStyle(Theme.Colors.sleep)
    }
}

/// Ticks on its own: iOS renders the elapsed time, so the app never wakes for it.
struct ElapsedTimer: View {
    let startedAt: Date

    var body: some View {
        Text(timerInterval: startedAt...Date.distantFuture, pauseTime: nil, countsDown: false, showsHours: true)
            .monospacedDigit()
            .multilineTextAlignment(.trailing)
            .foregroundStyle(Theme.Colors.sleep)
    }
}

/// From the sleep's start to the end of the expected wake window, with the window as a band. Past
/// the window it stays full and calm: no warning color.
struct WakeProgress: View {
    let state: SleepActivityAttributes.ContentState

    var body: some View {
        if let end = state.expectedWakeEnd, let start = state.expectedWakeStart,
            let point = state.expectedWakePoint,
            let fraction = SleepLiveActivityWakeTrack.windowStartFraction(
                startedAt: state.startedAt,
                window: PredictedTimeWindow(windowStart: start, pointEstimate: point, windowEnd: end))
        {
            VStack(spacing: 4) {
                ProgressView(
                    timerInterval: state.startedAt...end, countsDown: false, label: { EmptyView() },
                    currentValueLabel: { EmptyView() }
                )
                .progressViewStyle(.linear)
                .tint(Theme.Colors.sleep)
                .overlay(alignment: .leading) {
                    GeometryReader { geo in
                        Capsule()
                            .fill(Theme.Colors.sleep.opacity(0.35))
                            .frame(width: geo.size.width * (1 - fraction))
                            .offset(x: geo.size.width * fraction)
                    }
                    .frame(height: 4)
                    .allowsHitTesting(false)
                }
                HStack {
                    Text(state.startClockLabel)
                    Spacer()
                    if let label = state.wakeWindowLabel { Text(label) }
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(Theme.Colors.textSecondary)
            }
        }
    }
}

struct StopSleepButton: View {
    let context: ActivityViewContext<SleepActivityAttributes>
    var height: CGFloat = 44

    var body: some View {
        Button(intent: StopSleepLiveActivityIntent(eventId: context.attributes.eventId)) {
            Text(context.state.stopButtonTitle)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.Colors.bg)
                .frame(maxWidth: .infinity, minHeight: height)
                .background(Theme.Colors.sleep, in: .capsule)
        }
        .buttonStyle(.plain)
    }
}

/// The Watch's Smart Stack tile: a ring toward the wake window, "Asleep" (or the baby's name), the
/// elapsed time and "wake ~15:00".
struct WatchSleepView: View {
    let state: SleepActivityAttributes.ContentState

    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                if let end = state.expectedWakeEnd, end > state.startedAt {
                    ProgressView(
                        timerInterval: state.startedAt...end, countsDown: false, label: { EmptyView() },
                        currentValueLabel: { EmptyView() }
                    )
                    .progressViewStyle(.circular)
                    .tint(Theme.Colors.sleep)
                } else {
                    Circle().stroke(Theme.Colors.sleep.opacity(0.4), lineWidth: 4)
                }
                SleepIcon().font(.system(size: 13))
            }
            .frame(width: 42, height: 42)
            VStack(alignment: .leading, spacing: 0) {
                Text(state.watchTitle).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                ElapsedTimer(startedAt: state.startedAt)
                    .font(.system(size: 17, weight: .bold))
                    .multilineTextAlignment(.leading)
                if let wake = state.watchWakeLabel {
                    Text(wake).font(.system(size: 11)).foregroundStyle(Theme.Colors.textSecondary)
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(9)
    }
}
