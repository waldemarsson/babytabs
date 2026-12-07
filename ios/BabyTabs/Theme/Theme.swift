import CoreText
import SwiftUI

/// The design handoff's tokens (`frontend/design_handoff_babytabs/README.md`), named like the PWA's
/// CSS variables in `frontend/src/lib/styles/global.css`, which also adds `warning` and `lavender`.
/// Dark only: there is no light variant.
nonisolated enum Theme {
    enum Colors {
        static let bg = Color(hex: 0x15171a)
        static let surface = Color(hex: 0x1e2124)
        static let surfaceAlt = Color(hex: 0x262a2e)
        static let divider = Color(hex: 0xffffff, opacity: 0.08)

        static let textPrimary = Color(hex: 0xf3f2ef)
        static let textSecondary = Color(hex: 0x9ba0a6)
        static let textTertiary = Color(hex: 0x787d82)
        static let textDisabled = Color(hex: 0x565b60)

        static let sage = Color(hex: 0x8fb8a8)
        static let sageTextOn = Color(hex: 0x12201a)
        static let sageDark = Color(hex: 0x5f8a79)
        static let sageTintBg = Color(hex: 0x8fb8a8, opacity: 0.12)
        static let sageTintBorder = Color(hex: 0x8fb8a8, opacity: 0.35)

        static let peach = Color(hex: 0xe3a072)
        static let peachTextOn = Color(hex: 0x2b1a10)
        static let peachTintBg = Color(hex: 0xe3a072, opacity: 0.12)
        static let peachTintBorder = Color(hex: 0xe3a072, opacity: 0.35)

        static let danger = Color(hex: 0xc9776b)
        static let dangerBg = Color(hex: 0xc9776b, opacity: 0.12)
        static let dangerBorder = Color(hex: 0xc9776b, opacity: 0.4)
        /// The offline banner's text (PWA `OfflineBanner.svelte`).
        static let offlineText = Color(hex: 0xe0b3ac)

        static let warning = Color(hex: 0xd6a94a)
        static let warningBg = Color(hex: 0xd6a94a, opacity: 0.12)
        static let warningBorder = Color(hex: 0xd6a94a, opacity: 0.4)

        static let diaperPee = Color(hex: 0x8aa6d9)
        static let diaperPoop = Color(hex: 0xa9865f)

        static let lavender = Color(hex: 0xc99bd6)
        static let lavenderTintBg = Color(hex: 0xc99bd6, opacity: 0.12)
    }

    /// The handoff's type scale in Inter. `relativeTo:` lets Dynamic Type scale the fixed sizes.
    enum Fonts {
        static let screenTitle = inter(24, .heavy, relativeTo: .title2)
        static let hero = inter(20, .bold, relativeTo: .title3)
        static let body = inter(16, .semibold, relativeTo: .body)
        static let secondary = inter(14, .medium, relativeTo: .subheadline)
        /// Shown uppercase (`.textCase(.uppercase)`).
        static let micro = inter(12, .bold, relativeTo: .caption)
        static let button = inter(15, .bold, relativeTo: .body)
        // Today's smaller sizes (PWA `routes/+page.svelte` and its Today components).
        static let cardTitle = inter(17, .bold, relativeTo: .headline)
        static let tileValue = inter(14.5, .bold, relativeTo: .subheadline)
        static let row = inter(14.5, .regular, relativeTo: .subheadline)
        static let caption = inter(13, .medium, relativeTo: .footnote)
        static let rowTime = inter(12.5, .regular, relativeTo: .footnote)
        static let meta = inter(11, .regular, relativeTo: .caption2)
        /// Shown uppercase, tracked out.
        static let tileLabel = inter(10, .bold, relativeTo: .caption2)

        private static func inter(_ size: CGFloat, _ weight: Font.Weight, relativeTo style: Font.TextStyle) -> Font {
            .custom(fontFamily, size: size, relativeTo: style).weight(weight)
        }
    }

    enum Radius {
        static let card: CGFloat = 24
        static let field: CGFloat = 16
        static let tile: CGFloat = 18
        // Pills are `Capsule()`.
    }

    enum Spacing {
        static let screenHorizontal: CGFloat = 20
        static let cardStack: CGFloat = 16
        static let gridGap: CGFloat = 10
    }

    static let fontFamily = "Inter Variable"

    /// Registers the bundled Inter for this process, so the Info.plist needs no `UIAppFonts`.
    static func registerFonts() {
        guard let url = Bundle.main.url(forResource: "InterVariable", withExtension: "ttf") else {
            assertionFailure("InterVariable.ttf is missing from the app bundle")
            return
        }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }
}

private extension Color {
    nonisolated init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double(hex >> 16 & 0xff) / 255,
            green: Double(hex >> 8 & 0xff) / 255,
            blue: Double(hex & 0xff) / 255,
            opacity: opacity
        )
    }
}
