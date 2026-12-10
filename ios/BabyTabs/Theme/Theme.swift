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

        // Direction D's per-kind colors: C′'s hues, desaturated to sit on the grey surfaces
        // (`ios/Mockups/BabyTabsMockups/DirectionD.swift`, `soft`).
        static let sleep = Color(hex: 0x8f94f0)
        static let breastfeed = Color(hex: 0xf29e61)
        static let bottle = Color(hex: 0xebc46b)
        static let diaper = Color(hex: 0x61c4c2)
        static let vitaminD = Color(hex: 0xe885a8)
    }

    /// SF Pro on the system text styles, so Dynamic Type scales every size (direction D, B′).
    enum Fonts {
        static let screenTitle = Font.title2.weight(.bold)
        static let hero = Font.title3.weight(.bold)
        static let body = Font.body.weight(.semibold)
        static let secondary = Font.subheadline.weight(.medium)
        /// Shown uppercase (`.textCase(.uppercase)`).
        static let micro = Font.caption.weight(.bold)
        static let button = Font.body.weight(.semibold)
        static let cardTitle = Font.headline
        static let tileValue = Font.subheadline.weight(.semibold)
        static let row = Font.subheadline
        static let caption = Font.footnote.weight(.medium)
        static let rowTime = Font.footnote
        static let meta = Font.caption2
        /// Shown uppercase, tracked out.
        static let tileLabel = Font.caption2.weight(.bold)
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
}

extension Color {
    fileprivate nonisolated init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double(hex >> 16 & 0xff) / 255,
            green: Double(hex >> 8 & 0xff) / 255,
            blue: Double(hex & 0xff) / 255,
            opacity: opacity
        )
    }
}
