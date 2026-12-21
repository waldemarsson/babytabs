import BabyTabsCore
import SwiftUI

/// Ultra-Dim Night Mode's colors (SWF-68, SWF-76 D4): pure black, warm amber, no glass.
enum UltraDim {
    static let amber = Color(hex: 0xe0a060)
    static let amberDim = Color(hex: 0xe0a060, opacity: 0.6)
    static let amberFaint = Color(hex: 0xe0a060, opacity: 0.35)
    static let fill = Color(hex: 0x0f0d0a)
}

/// The colors Today and the sleep sheets read from the environment (`\.palette`): the normal dark
/// theme, or Ultra-Dim. Other screens keep reading `Theme.Colors` (spec D1).
struct Palette: Equatable {
    let isDim: Bool
    let bg: Color
    let surface: Color
    let surfaceAlt: Color
    let divider: Color
    let textPrimary: Color
    let textSecondary: Color
    let textTertiary: Color
    let textDisabled: Color
    let sage: Color
    let warning: Color
    let warningBg: Color
    let danger: Color
    /// Text and icons on a filled (running) surface.
    let onFill: Color

    func tint(_ kind: EventKind) -> Color { isDim ? UltraDim.amberDim : kind.tint }

    /// A running session's filled row or button.
    func runningFill(_ kind: EventKind) -> Color { isDim ? UltraDim.amber.opacity(0.16) : kind.tint }

    static let standard = Palette(
        isDim: false, bg: Theme.Colors.bg, surface: Theme.Colors.surface, surfaceAlt: Theme.Colors.surfaceAlt,
        divider: Theme.Colors.divider, textPrimary: Theme.Colors.textPrimary,
        textSecondary: Theme.Colors.textSecondary, textTertiary: Theme.Colors.textTertiary,
        textDisabled: Theme.Colors.textDisabled, sage: Theme.Colors.sage, warning: Theme.Colors.warning,
        warningBg: Theme.Colors.warningBg, danger: Theme.Colors.danger, onFill: Theme.Colors.bg)

    static let ultraDim = Palette(
        isDim: true, bg: .black, surface: UltraDim.fill, surfaceAlt: UltraDim.fill,
        divider: UltraDim.amber.opacity(0.1), textPrimary: UltraDim.amber, textSecondary: UltraDim.amberDim,
        textTertiary: UltraDim.amberFaint, textDisabled: UltraDim.amberFaint.opacity(0.5), sage: UltraDim.amberDim,
        warning: UltraDim.amber, warningBg: UltraDim.amber.opacity(0.1), danger: UltraDim.amber, onFill: UltraDim.amber)
}

extension EnvironmentValues {
    @Entry var palette = Palette.standard
}
