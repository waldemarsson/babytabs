import BabyTabsCore
import SwiftUI
import Testing
import UIKit

@testable import BabyTabs

/// AC7: every color token equals its source in frontend/src/lib/styles/global.css (which carries
/// the handoff's values plus the PWA's additions).
struct ThemeTests {
    private typealias C = Theme.Colors

    static let tokens: [(String, Color, String)] = [
        ("bg", C.bg, "#15171a"),
        ("surface", C.surface, "#1e2124"),
        ("surfaceAlt", C.surfaceAlt, "#262a2e"),
        ("divider", C.divider, "rgba(255,255,255,0.08)"),
        ("textPrimary", C.textPrimary, "#f3f2ef"),
        ("textSecondary", C.textSecondary, "#9ba0a6"),
        ("textTertiary", C.textTertiary, "#787d82"),
        ("textDisabled", C.textDisabled, "#565b60"),
        ("sage", C.sage, "#8fb8a8"),
        ("sageTextOn", C.sageTextOn, "#12201a"),
        ("sageDark", C.sageDark, "#5f8a79"),
        ("sageTintBg", C.sageTintBg, "rgba(143,184,168,0.12)"),
        ("sageTintBorder", C.sageTintBorder, "rgba(143,184,168,0.35)"),
        ("peach", C.peach, "#e3a072"),
        ("peachTextOn", C.peachTextOn, "#2b1a10"),
        ("peachTintBg", C.peachTintBg, "rgba(227,160,114,0.12)"),
        ("peachTintBorder", C.peachTintBorder, "rgba(227,160,114,0.35)"),
        ("danger", C.danger, "#c9776b"),
        ("dangerBg", C.dangerBg, "rgba(201,119,107,0.12)"),
        ("dangerBorder", C.dangerBorder, "rgba(201,119,107,0.4)"),
        ("warning", C.warning, "#d6a94a"),
        ("warningBg", C.warningBg, "rgba(214,169,74,0.12)"),
        ("warningBorder", C.warningBorder, "rgba(214,169,74,0.4)"),
        ("diaperPee", C.diaperPee, "#8aa6d9"),
        ("diaperPoop", C.diaperPoop, "#a9865f"),
        ("lavender", C.lavender, "#c99bd6"),
        ("lavenderTintBg", C.lavenderTintBg, "rgba(201,155,214,0.12)"),
        // Direction D's per-kind colors (ios/Mockups/BabyTabsMockups/DirectionD.swift `soft`).
        ("sleep", C.sleep, "#8f94f0"),
        ("breastfeed", C.breastfeed, "#f29e61"),
        ("bottle", C.bottle, "#ebc46b"),
        ("diaper", C.diaper, "#61c4c2"),
        ("vitaminD", C.vitaminD, "#e885a8"),
    ]

    /// `#rrggbb` or `rgba(r,g,b,a)` → 0–255 channels and alpha.
    private static func parse(_ css: String) -> (r: Int, g: Int, b: Int, a: Double) {
        if css.hasPrefix("#") {
            let v = Int(css.dropFirst(), radix: 16)!
            return (v >> 16 & 0xff, v >> 8 & 0xff, v & 0xff, 1)
        }
        let parts = css.dropFirst(5).dropLast().split(separator: ",").map { Double($0)! }
        return (Int(parts[0]), Int(parts[1]), Int(parts[2]), parts[3])
    }

    @Test(arguments: tokens)
    func colorMatchesItsSource(name: String, color: Color, css: String) {
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark)).getRed(
            &r, green: &g, blue: &b, alpha: &a)
        let expected = Self.parse(css)
        #expect(Int((r * 255).rounded()) == expected.r)
        #expect(Int((g * 255).rounded()) == expected.g)
        #expect(Int((b * 255).rounded()) == expected.b)
        #expect(abs(Double(a) - expected.a) < 0.001)
    }

    @Test func accentColorAssetIsSage() throws {
        let accent = try #require(UIColor(named: "AccentColor"))
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        accent.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark)).getRed(
            &r, green: &g, blue: &b, alpha: &a)
        #expect([r, g, b].map { Int(($0 * 255).rounded()) } == [0x8f, 0xb8, 0xa8])
    }

    @Test func layoutTokensMatchTheHandoff() {
        #expect(Theme.Radius.card == 24)
        #expect(Theme.Radius.field == 16)
        #expect(Theme.Radius.tile == 18)
        #expect(Theme.Spacing.screenHorizontal == 20)
        #expect(Theme.Spacing.cardStack == 16)
        #expect(Theme.Spacing.gridGap == 10)
    }

    // Unit tests are hosted in the app: SF Pro only, no bundled font registered at launch.
    @Test func noBundledFontIsRegistered() {
        #expect(UIFont(name: "InterVariable", size: 16) == nil)
        #expect(Bundle.main.url(forResource: "InterVariable", withExtension: "ttf") == nil)
    }

    @MainActor @Test func eventKindsUseTheirKindColor() {
        #expect(EventKind.sleep.tint == C.sleep)
        #expect(EventKind.breastfeed.tint == C.breastfeed)
        #expect(EventKind.bottle.tint == C.bottle)
        #expect(EventKind.diaper.tint == C.diaper)
        #expect(EventKind.vitaminD.tint == C.vitaminD)
    }
}

/// AC6: the diaper is the custom symbol from the asset catalog, not `humidity`.
struct DiaperSymbolTests {
    @MainActor @Test func diaperKindUsesTheCustomSymbol() {
        #expect(EventKind.diaper.symbol == "diaper")
    }

    @Test func diaperSymbolLoadsAsATemplate() throws {
        let image = try #require(UIImage(named: "diaper"))
        #expect(image.isSymbolImage)
    }
}

/// SWF-54 AC3: the breastfeed kind uses the custom parent-and-baby symbol, not `circle.circle`.
struct BreastfeedSymbolTests {
    @MainActor @Test func breastfeedKindUsesTheCustomSymbol() {
        #expect(EventKind.breastfeed.symbol == "breastfeed")
    }

    @Test func breastfeedSymbolLoadsAsATemplate() throws {
        let image = try #require(UIImage(named: "breastfeed"))
        #expect(image.isSymbolImage)
    }
}
