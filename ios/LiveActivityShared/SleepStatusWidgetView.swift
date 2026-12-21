import AppIntents
import BabyTabsCore
import SwiftUI
import WidgetKit

struct SleepWidgetEntry: TimelineEntry {
    let date: Date
    let content: SleepWidgetContent
    let language: String
    var bundle: Bundle = .main

    var copy: SleepWidgetCopy { SleepWidgetCopy(language: language, bundle: bundle) }
}

/// Shared widget view rendered by `SleepStatusWidget` in `BabyTabsWidgets` and by the Debug preview
/// gallery in `BabyTabs` so screenshots inspect the exact production layout.
struct SleepStatusWidgetView: View {
    let entry: SleepWidgetEntry
    #if DEBUG
    var previewFamily: WidgetFamily? = nil
    var previewShowsBackground: Bool? = nil
    var previewVibrant = false
    #endif

    @Environment(\.widgetFamily) private var family
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    @Environment(\.widgetRenderingMode) private var renderingMode

    private var copy: SleepWidgetCopy { entry.copy }

    private var effectiveFamily: WidgetFamily {
        #if DEBUG
        previewFamily ?? family
        #else
        family
        #endif
    }

    private var effectiveShowsBackground: Bool {
        #if DEBUG
        previewShowsBackground ?? showsBackground
        #else
        showsBackground
        #endif
    }

    private var isFullColor: Bool {
        #if DEBUG
        if previewVibrant { return false }
        #endif
        return renderingMode == .fullColor
    }

    private var primaryText: Color { isFullColor ? Theme.Colors.textPrimary : .primary }
    private var secondaryText: Color { isFullColor ? Theme.Colors.textSecondary : .secondary }

    private var deepLink: URL? {
        if case .ready(let snapshot) = entry.content {
            return SleepLiveActivityDeepLink.url(babyId: snapshot.babyId)
        }
        return nil
    }

    var body: some View {
        Group {
            switch effectiveFamily {
            case .accessoryCircular:
                circularView
            case .accessoryRectangular:
                rectangularView
            case .accessoryInline:
                inlineView
            case .systemMedium:
                mediumView
            default:
                smallView
            }
        }
        .widgetURL(deepLink)
        .containerBackground(for: .widget) {
            Theme.Colors.surface
        }
    }

    // MARK: Lock Screen Accessory Families

    @ViewBuilder
    private var circularView: some View {
        switch entry.content {
        case .ready(let snapshot):
            if let track = snapshot.track {
                Gauge(value: track.nowFraction, in: 0...1) {
                    Image(systemName: copy.statusIcon(snapshot.status))
                } currentValueLabel: {
                    Text(copy.circularValue(snapshot))
                        .font(.system(size: 11, weight: .bold).monospacedDigit())
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                }
                .gaugeStyle(.accessoryCircularCapacity)
                .tint(Theme.Colors.sleep)
                .widgetAccentable()
            } else {
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 1) {
                        Image(systemName: copy.statusIcon(snapshot.status))
                            .font(.system(size: 13, weight: .semibold))
                            .widgetAccentable()
                        Text(copy.circularValue(snapshot))
                            .font(.system(size: 11, weight: .bold).monospacedDigit())
                            .minimumScaleFactor(0.6)
                            .lineLimit(1)
                    }
                }
            }
        case .sleepTrackingOff:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "moon.zzz")
                    .font(.system(size: 18))
            }
        case .needsSetup:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "moon.stars")
                    .font(.system(size: 18))
            }
        }
    }

    @ViewBuilder
    private var rectangularView: some View {
        switch entry.content {
        case .ready(let snapshot):
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Image(systemName: copy.statusIcon(snapshot.status))
                        .font(.caption2.weight(.semibold))
                        .widgetAccentable()
                    Text(rectangularHeader(snapshot))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                if let window = snapshot.window {
                    Text(SleepWidgetCopy.timeWindow(window, in: snapshot.timeZone))
                        .font(.headline.weight(.bold).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                } else {
                    Text(copy.statusHeadline(snapshot, compact: true))
                        .font(.headline.weight(.bold).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                if let detail = rectangularDetail(snapshot) {
                    Text(detail)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .sleepTrackingOff(let babyName):
            VStack(alignment: .leading, spacing: 2) {
                Text(babyName).font(.caption2.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
                Text(copy.sleepTrackingOff).font(.caption.weight(.semibold)).lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .needsSetup:
            Text(copy.openApp).font(.caption.weight(.semibold)).lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var inlineView: some View {
        switch entry.content {
        case .ready(let snapshot):
            Label {
                Text(copy.inlineText(snapshot))
            } icon: {
                Image(systemName: copy.statusIcon(snapshot.status))
            }
        case .sleepTrackingOff:
            Label {
                Text(copy.sleepTrackingOff)
            } icon: {
                Image(systemName: "moon.zzz")
            }
        case .needsSetup:
            Label {
                Text(copy.openApp)
            } icon: {
                Image(systemName: "moon.stars")
            }
        }
    }

    // MARK: Home Screen & StandBy Families

    @ViewBuilder
    private var smallView: some View {
        switch entry.content {
        case .ready(let snapshot):
            VStack(alignment: .leading, spacing: effectiveShowsBackground ? 6 : 8) {
                HStack(spacing: 6) {
                    Image(systemName: copy.statusIcon(snapshot.status))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(isFullColor ? Theme.Colors.sleep : .primary)
                        .widgetAccentable()
                    Text(snapshot.babyName)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(secondaryText)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }

                Text(copy.statusHeadline(snapshot))
                    .font(.headline.weight(.bold).monospacedDigit())
                    .foregroundStyle(primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                if let since = snapshot.noSleepSince {
                    Text(copy.noSleepLoggedSince(since, in: snapshot.timeZone))
                        .font(.caption2)
                        .foregroundStyle(secondaryText)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                } else if let target = snapshot.target, let window = snapshot.window, let phase = snapshot.phase {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(copy.targetTitle(target)) \(SleepWidgetCopy.timeWindow(window, in: snapshot.timeZone))")
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(primaryText.opacity(0.92))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        Text(copy.phaseLabel(phase, window: window, now: snapshot.date))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(secondaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                }

                Spacer(minLength: 2)

                toggleButton(snapshot, compact: true)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(effectiveShowsBackground ? 0 : 4)
        case .sleepTrackingOff(let babyName):
            statusMessageView(icon: "moon.zzz", title: copy.sleepTrackingOff, subtitle: babyName)
        case .needsSetup:
            statusMessageView(icon: "moon.stars", title: copy.openApp, subtitle: nil)
        }
    }

    @ViewBuilder
    private var mediumView: some View {
        switch entry.content {
        case .ready(let snapshot):
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: copy.statusIcon(snapshot.status))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(isFullColor ? Theme.Colors.sleep : .primary)
                            .widgetAccentable()
                        Text(snapshot.babyName)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(secondaryText)
                            .lineLimit(1)
                    }

                    Text(copy.statusHeadline(snapshot))
                        .font(.title3.weight(.bold).monospacedDigit())
                        .foregroundStyle(primaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                    if let since = snapshot.noSleepSince {
                        Text(copy.noSleepLoggedSince(since, in: snapshot.timeZone))
                            .font(.caption)
                            .foregroundStyle(secondaryText)
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                    } else if let target = snapshot.target, let window = snapshot.window, let phase = snapshot.phase {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(
                                "\(copy.targetTitle(target)) \(SleepWidgetCopy.timeWindow(window, in: snapshot.timeZone))"
                            )
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(primaryText.opacity(0.92))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            Text(copy.phaseLabel(phase, window: window, now: snapshot.date))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(secondaryText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                    }

                    if let track = snapshot.track {
                        SleepWidgetProgressBar(track: track, isFullColor: isFullColor)
                            .padding(.top, 2)
                    }

                    Spacer(minLength: 0)

                    if snapshot.todaySleepMinutes > 0 {
                        Text(copy.todayTotal(snapshot.todaySleepMinutes))
                            .font(.caption2.weight(.medium).monospacedDigit())
                            .foregroundStyle(secondaryText)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

                toggleButton(snapshot, compact: false)
                    .frame(width: 108)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(effectiveShowsBackground ? 0 : 4)
        case .sleepTrackingOff(let babyName):
            statusMessageView(icon: "moon.zzz", title: copy.sleepTrackingOff, subtitle: babyName)
        case .needsSetup:
            statusMessageView(icon: "moon.stars", title: copy.openApp, subtitle: nil)
        }
    }

    private func toggleButton(_ snapshot: SleepWidgetSnapshot, compact: Bool) -> some View {
        Button(intent: ToggleSleepWidgetIntent(babyId: snapshot.babyId, stopEventId: snapshot.stopEventId)) {
            Group {
                if compact {
                    Text(copy.actionTitle(isAsleep: snapshot.isAsleep))
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: snapshot.isAsleep ? "sun.max.fill" : "moon.zzz.fill")
                            .font(.system(size: 18, weight: .semibold))
                        Text(copy.actionTitle(isAsleep: snapshot.isAsleep))
                            .font(.caption.weight(.semibold))
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .minimumScaleFactor(0.75)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, 8)
                }
            }
            .foregroundStyle(isFullColor ? Theme.Colors.bg : .primary)
            .background {
                if isFullColor {
                    RoundedRectangle(cornerRadius: compact ? 999 : Theme.Radius.card, style: .continuous)
                        .fill(Theme.Colors.sleep)
                } else {
                    RoundedRectangle(cornerRadius: compact ? 999 : Theme.Radius.card, style: .continuous)
                        .fill(.primary.opacity(0.18))
                        .overlay {
                            RoundedRectangle(cornerRadius: compact ? 999 : Theme.Radius.card, style: .continuous)
                                .strokeBorder(.primary.opacity(0.35), lineWidth: 1)
                        }
                }
            }
            .widgetAccentable()
        }
        .buttonStyle(.plain)
    }

    private func statusMessageView(icon: String, title: String, subtitle: String?) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(isFullColor ? Theme.Colors.sleep : .primary)
                .widgetAccentable()
            if let subtitle {
                Text(subtitle)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(secondaryText)
                    .lineLimit(1)
            }
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(primaryText)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func rectangularHeader(_ snapshot: SleepWidgetSnapshot) -> String {
        let base: String
        if let target = snapshot.target {
            base = copy.targetTitle(target)
        } else if case .asleep = snapshot.status {
            base = copy.asleep
        } else if case .awake = snapshot.status {
            base = copy.awake
        } else {
            base = copy.notYet
        }
        return snapshot.showBabyName ? "\(snapshot.babyName) · \(base)" : base
    }

    private func rectangularDetail(_ snapshot: SleepWidgetSnapshot) -> String? {
        if let since = snapshot.noSleepSince {
            return copy.noSleepLoggedSince(since, in: snapshot.timeZone)
        }
        guard let phase = snapshot.phase, let window = snapshot.window else {
            return nil
        }
        switch phase {
        case .beforeWindow:
            return copy.statusHeadline(snapshot, compact: true)
        case .windowOpen, .pastWindow:
            return copy.phaseLabel(phase, window: window, now: snapshot.date)
        }
    }
}

/// Calm linear progress bar with the predicted window band highlighted.
private struct SleepWidgetProgressBar: View {
    let track: SleepTrack
    let isFullColor: Bool

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let windowX = width * track.windowStartFraction
            let windowWidth = max(4, width * (1 - track.windowStartFraction))
            let doneWidth = max(0, width * track.nowFraction)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(isFullColor ? .white.opacity(0.14) : .primary.opacity(0.14))
                Capsule()
                    .fill((isFullColor ? Theme.Colors.sleep : .primary).opacity(0.35))
                    .frame(width: windowWidth)
                    .offset(x: windowX)
                Capsule()
                    .fill(isFullColor ? Theme.Colors.sleep : .primary)
                    .frame(width: doneWidth)
                    .widgetAccentable()
            }
        }
        .frame(height: 6)
    }
}
