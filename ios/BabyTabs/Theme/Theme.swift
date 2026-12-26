import SwiftUI

/// The design tokens documented in `DESIGN.md` §2. Dark only: there is no light variant.
/// Shared with `BabyTabsWidgets` (SwiftUI only), so nothing here may depend on app or `BabyTabsCore` types.
nonisolated enum Theme {
    enum Colors {
        static let bg = Color(hex: 0x15171a)
        static let surface = Color(hex: 0x1e2124)
        static let surfaceAlt = Color(hex: 0x262a2e)
        static let divider = Color(hex: 0xffffff, opacity: 0.08)

        static let textPrimary = Color(hex: 0xf3f2ef)
        static let textSecondary = Color(hex: 0x9ba0a6)
        static let textTertiary = Color(hex: 0x8d9298)
        static let textDisabled = Color(hex: 0x565b60)

        static let sage = Color(hex: 0x8fb8a8)
        static let sageTextOn = Color(hex: 0x12201a)

        /// Today's monitor strip with sound in the room, and when the room can't be heard; each with its second line.
        static let monitorSound = Color(hex: 0x24443a)
        static let onMonitorSound = Color(hex: 0xc4ddd3)
        static let monitorLost = Color(hex: 0x5a2f2a)
        static let onMonitorLost = Color(hex: 0xf0d3ce)

        static let peach = Color(hex: 0xe3a072)

        static let danger = Color(hex: 0xc9776b)

        static let warning = Color(hex: 0xd6a94a)
        static let warningBg = Color(hex: 0xd6a94a, opacity: 0.12)

        static let diaperPee = Color(hex: 0x8aa6d9)
        static let diaperPoop = Color(hex: 0xa9865f)

        static let lavender = Color(hex: 0xc99bd6)

        // Direction D's per-kind colors: C′'s hues, desaturated to sit on the grey surfaces
        // (`ios/Mockups/BabyTabsMockups/DirectionD.swift`, `soft`).
        static let sleep = Color(hex: 0x8f94f0)
        /// Night sleep on the Sleep charts: a deeper shade of `sleep`, so night and naps read apart.
        static let sleepNight = Color(hex: 0x5c61c4)
        /// The Sleep card while the baby sleeps, and the secondary text on it.
        static let sleepCard = Color(hex: 0x34375c)
        static let onSleepCard = Color(hex: 0xd0d2f5)
        /// Time awake in the Sleep card's bar: neutral, so purple only means sleep.
        static let awake = Color(hex: 0xc9c7bf)
        static let breastfeed = Color(hex: 0xf29e61)
        static let bottle = Color(hex: 0xebc46b)
        static let diaper = Color(hex: 0x61c4c2)
        static let vitaminD = Color(hex: 0xe885a8)
    }

    /// SF Pro on the system text styles, so Dynamic Type scales every size (direction D, B′).
    enum Fonts {
        static let screenTitle = Font.title2.weight(.bold)
        /// The Sleep card's two answers.
        static let cardValue = Font.title.weight(.bold)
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
        /// 12 pt helper notes and track labels.
        static let note = Font.caption
        /// A running timer's large readout.
        static let timer = Font.largeTitle.weight(.bold)
    }

    enum Radius {
        static let card: CGFloat = 16
        static let field: CGFloat = 16
        // Pills are `Capsule()`.
    }

    enum Spacing {
        static let screenHorizontal: CGFloat = 16
    }
}

extension Color {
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
