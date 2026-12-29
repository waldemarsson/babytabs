import BabyTabsCore
import SwiftUI
import Testing
import UIKit

@testable import BabyTabs

/// SWF-115 AC1: Ultra-Dim's amber stays readable (WCAG AA) on every surface it is drawn on.
@MainActor struct PaletteTests {
    private typealias RGB = (r: Double, g: Double, b: Double)
    private static let dim = Palette.ultraDim

    /// `color` composited over the opaque `background`, in sRGB 0–1.
    private static func resolve(_ color: Color, over background: RGB = (0, 0, 0)) -> RGB {
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark)).getRed(
            &r, green: &g, blue: &b, alpha: &a)
        let alpha = Double(a)
        return (
            Double(r) * alpha + background.r * (1 - alpha), Double(g) * alpha + background.g * (1 - alpha),
            Double(b) * alpha + background.b * (1 - alpha)
        )
    }

    /// WCAG 2.x relative luminance.
    private static func luminance(_ c: RGB) -> Double {
        func channel(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b)
    }

    private static func ratio(_ a: RGB, _ b: RGB) -> Double {
        let (l1, l2) = (luminance(a), luminance(b))
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }

    /// `foreground` drawn on the opaque `background` color.
    private static func contrast(_ foreground: Color, on background: Color) -> Double {
        let bg = resolve(background)
        return ratio(resolve(foreground, over: bg), bg)
    }

    @Test(arguments: ["bg", "surface", "surfaceNested"])
    func bodyTextMeetsAA(surface: String) {
        let background = [
            "bg": Self.dim.bg, "surface": Self.dim.surface, "surfaceNested": Self.dim.surfaceNested,
        ][surface]!
        let primary = Self.contrast(Self.dim.textPrimary, on: background)
        let secondary = Self.contrast(Self.dim.textSecondary, on: background)
        #expect(primary >= 4.5, "textPrimary on \(surface): \(primary)")
        #expect(secondary >= 4.5, "textSecondary on \(surface): \(secondary)")
    }

    @Test func filledButtonLabelMeetsAA() {
        // A filled button: `amberDim` (sage) over the black screen, `onSage` label on it.
        let fill = Self.resolve(Self.dim.sage)
        let label = Self.resolve(Self.dim.onSage, over: fill)
        let value = Self.ratio(label, fill)
        #expect(value >= 4.5, "onSage on sage: \(value)")
        #expect(Self.contrast(Self.dim.bg, on: UltraDim.amberDim) >= 4.5)
    }

    @Test func twoTonePairsReadApart() {
        let deep = Self.resolve(UltraDim.amberDeep)
        let amber = Self.resolve(UltraDim.amber)
        let value = Self.ratio(amber, deep)
        #expect(value >= 3, "amber vs amberDeep: \(value)")
        #expect(Self.dim.sleepNight != Self.dim.sleepNap)
        #expect(Self.dim.diaperPee != Self.dim.diaperPoop)
        #expect(Self.ratio(Self.resolve(Self.dim.sleepNap), Self.resolve(Self.dim.sleepNight)) >= 3)
        #expect(Self.ratio(Self.resolve(Self.dim.diaperPee), Self.resolve(Self.dim.diaperPoop)) >= 3)
    }

    /// SWF-174 AC22: the dimmest text is readable on every surface and still dimmer than the next level.
    @Test func tertiaryTextMeetsAA() {
        let s = Palette.standard
        for surface in [s.bg, s.surface, s.surfaceAlt] {
            let tertiary = Self.contrast(s.textTertiary, on: surface)
            #expect(tertiary >= 4.5, "textTertiary: \(tertiary)")
            #expect(tertiary < Self.contrast(s.textSecondary, on: surface))
        }
    }

    /// SWF-174 AC22: every text on Today's Sleep card, rows and timeline, on what it is drawn on.
    @Test(arguments: [false, true])
    func todaysTextMeetsAA(dim: Bool) {
        let p = dim ? Palette.ultraDim : .standard
        func check(_ text: [Color], on background: RGB, _ name: String) {
            for color in text {
                let value = Self.ratio(Self.resolve(color, over: background), background)
                #expect(value >= 4.5, "\(name), dim \(p.isDim): \(value)")
            }
        }
        let card = Self.resolve(p.surfaceAlt)
        check([p.textPrimary, p.textSecondary, p.tint(.sleep)], on: card, "card")
        check([p.textPrimary, p.onSleepCard], on: Self.resolve(p.sleepCard), "asleep card")
        check([p.textPrimary, p.textSecondary], on: Self.resolve(p.bg), "timeline")
        check([p.warning, p.textPrimary], on: Self.resolve(p.warningBg, over: card), "late row")
        for kind in [EventKind.breastfeed, .bottle] {
            check([p.onFill, p.onFillSecondary], on: Self.resolve(p.runningFill(kind), over: card), "running row")
        }
    }

    /// SWF-176: every text on the strip, and its icon, in each color.
    @Test(arguments: [false, true])
    func theMonitorStripMeetsAA(dim: Bool) {
        let p = dim ? Palette.ultraDim : .standard
        for tone in [MonitorStatus.Tone.quiet, .sound, .reconnecting, .notHeard] {
            let strip = p.strip(tone)
            let fill = Self.resolve(strip.fill)
            for color in [strip.title, strip.detail, strip.warning] {
                let value = Self.ratio(Self.resolve(color, over: fill), fill)
                #expect(value >= 4.5, "\(tone), dim \(dim): \(value)")
            }
            let badge = Self.resolve(strip.badge, over: fill)
            #expect(Self.ratio(Self.resolve(strip.icon, over: badge), badge) >= 3, "\(tone) icon, dim \(dim)")
            if dim {
                for color in [fill, badge] { #expect(color.r >= color.g && color.g >= color.b, "\(tone)") }
            }
        }
        #expect(p.strip(.quiet).icon != p.strip(.reconnecting).icon || dim)
        #expect((p.strip(.sound).outline != nil) == dim)
    }

    @Test func timelineDots() {
        let s = Palette.standard
        #expect(s.timelineDot(.sleep, isNight: true).fill == Theme.Colors.sleepNight)
        #expect(s.timelineDot(.sleep, isNight: false).fill == Theme.Colors.sleep)
        #expect(Self.dim.timelineDot(.sleep, isNight: true).fill == UltraDim.fillElevated)
        #expect(Self.dim.timelineDot(.bottle, isNight: false).icon == UltraDim.amberDim)
    }

    /// No blue light: every Ultra-Dim color is warm (red ≥ green ≥ blue).
    @Test func ultraDimColorsAreWarm() {
        let colors = [
            Self.dim.textPrimary, Self.dim.textSecondary, Self.dim.sage, Self.dim.peach, Self.dim.danger,
            Self.dim.sleepNight, Self.dim.sleepNap, Self.dim.diaperPee, Self.dim.diaperPoop, Self.dim.surface,
            Self.dim.surfaceNested, Self.dim.sleepCard, Self.dim.onSleepCard, Self.dim.tint(.diaper),
            Self.dim.tint(.vitaminD),
        ]
        for color in colors {
            let c = Self.resolve(color)
            #expect(c.r >= c.g && c.g >= c.b, "\(c)")
        }
    }

    /// The standard palette is the normal theme, token for token.
    @Test func standardMatchesTheme() {
        let s = Palette.standard
        #expect(s.surfaceNested == Theme.Colors.surfaceAlt)
        #expect(s.onSage == Theme.Colors.sageTextOn)
        #expect(s.peach == Theme.Colors.peach)
        #expect(s.sleepNight == Theme.Colors.sleepNight)
        #expect(s.sleepNap == Theme.Colors.sleep)
        #expect(s.diaperPee == Theme.Colors.diaperPee)
        #expect(s.diaperPoop == Theme.Colors.diaperPoop)
        #expect(s.tint(.bottle) == EventKind.bottle.tint)
        #expect(s.tint(.solids) == EventKind.solids.tint && Palette.ultraDim.tint(.solids) == UltraDim.amberDim)
        #expect(s.badge(.diaper) == EventKind.diaper.tint.opacity(0.16))
    }
}
