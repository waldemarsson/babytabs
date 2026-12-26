import BabyTabsCore
import SwiftUI

/// Ultra-Dim Night Mode's colors (SWF-68, SWF-76 D4): pure black, warm amber, no glass.
enum UltraDim {
    static let amber = Color(hex: 0xe0a060)
    /// 0.70, not 0.60: secondary text and filled-button labels need WCAG AA 4.5:1 on black (SWF-115 D1).
    static let amberDim = Color(hex: 0xe0a060, opacity: 0.7)
    static let amberFaint = Color(hex: 0xe0a060, opacity: 0.35)
    /// The second tone of a two-tone pair (night vs nap, pee vs poop): 3:1 from `amber`, still no blue light.
    static let amberDeep = Color(hex: 0x7a532c)
    static let fill = Color(hex: 0x0f0d0a)
    /// Something nested inside a `fill` card, so it doesn't vanish into it.
    static let fillElevated = Color(hex: 0x1a1510)
}

/// The colors every screen reads from the environment (`\.palette`): the normal dark theme, or
/// Ultra-Dim. Only widgets and Live Activities read `Theme.Colors` directly (SWF-115).
struct Palette: Equatable {
    let isDim: Bool
    let bg: Color
    let surface: Color
    let surfaceAlt: Color
    /// Something drawn inside a `surface` card (a track, an inner row, a selected row).
    let surfaceNested: Color
    let divider: Color
    let textPrimary: Color
    let textSecondary: Color
    let textTertiary: Color
    let textDisabled: Color
    let sage: Color
    /// Text and icons on a `sage` fill.
    let onSage: Color
    let peach: Color
    let warning: Color
    let warningBg: Color
    let danger: Color
    /// Text and icons on a filled (running) surface.
    let onFill: Color
    let sleepNight: Color
    let sleepNap: Color
    /// The Sleep card while the baby sleeps, and the secondary text on it.
    let sleepCard: Color
    let onSleepCard: Color
    /// Time awake in the Sleep card's bar.
    let awake: Color
    let diaperPee: Color
    let diaperPoop: Color

    func tint(_ kind: EventKind) -> Color { isDim ? UltraDim.amberDim : kind.tint }

    /// A kind's icon chip background.
    func badge(_ kind: EventKind) -> Color { tint(kind).opacity(0.16) }

    /// A running session's filled row or button.
    func runningFill(_ kind: EventKind) -> Color { isDim ? UltraDim.amber.opacity(0.16) : kind.tint }

    /// A running row's second line: 0.85 keeps 4.5:1 on both themes' fills.
    var onFillSecondary: Color { onFill.opacity(0.85) }

    /// A timeline dot and its icon: night sleep is darker than a nap; Ultra-Dim's dots are all dark.
    func timelineDot(_ kind: EventKind, isNight: Bool) -> (fill: Color, icon: Color) {
        isDim ? (surfaceNested, tint(kind)) : (isNight ? sleepNight : tint(kind), bg)
    }

    /// Today's monitor strip.
    struct Strip: Equatable {
        let fill: Color
        let title: Color
        let detail: Color
        let icon: Color
        let badge: Color
        /// The low volume line.
        let warning: Color
        var outline: Color?
    }

    /// Ultra-Dim has neither green nor red: sound gets an outline and trouble a filled strip.
    func strip(_ tone: MonitorStatus.Tone) -> Strip {
        switch tone {
        case .quiet, .reconnecting:
            Strip(
                fill: surfaceAlt, title: textPrimary, detail: textSecondary, icon: tone == .quiet ? sage : warning,
                badge: isDim ? surfaceNested : (tone == .quiet ? sage : warning).opacity(0.16), warning: warning)
        case .sound:
            Strip(
                fill: isDim ? surfaceAlt : Theme.Colors.monitorSound, title: textPrimary,
                detail: isDim ? textSecondary : Theme.Colors.onMonitorSound, icon: isDim ? textPrimary : sage,
                badge: isDim ? surfaceNested : sage.opacity(0.18), warning: warning,
                outline: isDim ? UltraDim.amber : nil)
        case .notHeard:
            Strip(
                fill: isDim ? UltraDim.amber : Theme.Colors.monitorLost, title: isDim ? .black : textPrimary,
                detail: isDim ? .black : Theme.Colors.onMonitorLost, icon: isDim ? UltraDim.amber : bg,
                badge: isDim ? .black : danger, warning: isDim ? .black : warning)
        }
    }

    static let standard = Palette(
        isDim: false, bg: Theme.Colors.bg, surface: Theme.Colors.surface, surfaceAlt: Theme.Colors.surfaceAlt,
        surfaceNested: Theme.Colors.surfaceAlt, divider: Theme.Colors.divider, textPrimary: Theme.Colors.textPrimary,
        textSecondary: Theme.Colors.textSecondary, textTertiary: Theme.Colors.textTertiary,
        textDisabled: Theme.Colors.textDisabled, sage: Theme.Colors.sage, onSage: Theme.Colors.sageTextOn,
        peach: Theme.Colors.peach, warning: Theme.Colors.warning, warningBg: Theme.Colors.warningBg,
        danger: Theme.Colors.danger, onFill: Theme.Colors.bg, sleepNight: Theme.Colors.sleepNight,
        sleepNap: Theme.Colors.sleep, sleepCard: Theme.Colors.sleepCard, onSleepCard: Theme.Colors.onSleepCard,
        awake: Theme.Colors.awake, diaperPee: Theme.Colors.diaperPee, diaperPoop: Theme.Colors.diaperPoop)

    static let ultraDim = Palette(
        isDim: true, bg: .black, surface: UltraDim.fill, surfaceAlt: UltraDim.fill,
        surfaceNested: UltraDim.fillElevated, divider: UltraDim.amber.opacity(0.1), textPrimary: UltraDim.amber,
        textSecondary: UltraDim.amberDim, textTertiary: UltraDim.amberFaint,
        textDisabled: UltraDim.amberFaint.opacity(0.5), sage: UltraDim.amberDim, onSage: .black,
        peach: UltraDim.amber, warning: UltraDim.amber, warningBg: UltraDim.amber.opacity(0.1),
        danger: UltraDim.amber, onFill: UltraDim.amber, sleepNight: UltraDim.amberDeep, sleepNap: UltraDim.amber,
        sleepCard: UltraDim.fillElevated, onSleepCard: UltraDim.amberDim, awake: UltraDim.amberFaint,
        diaperPee: UltraDim.amber, diaperPoop: UltraDim.amberDeep)

    /// Whether Night Mode is on at `now` for `window` (the selected baby's night).
    static func current(_ settings: NightModeSettings, at now: Date, window: NightWindow) -> Palette {
        settings.isActive(at: now, window: window) ? .ultraDim : .standard
    }
}

extension EnvironmentValues {
    @Entry var palette = Palette.standard
}
