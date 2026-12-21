# DESIGN.md — BabyTabs

The design as shipped, for design and UX work. Paths are relative to `ios/` unless they start with `docs/`.
Visual direction "D" (B′ × C′) won the mockup exploration in `Mockups/` (see `Mockups/README.md`).

## 1. Platforms

- **iOS 27.0+**: `IPHONEOS_DEPLOYMENT_TARGET = 27.0` (`BabyTabs.xcodeproj/project.pbxproj`). Uses Liquid Glass (`glassEffect`, `.buttonStyle(.glass)`).
- **iPhone only**: `TARGETED_DEVICE_FAMILY = 1` on every target. Portrait plus both landscape orientations on iPhone (`INFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone`).
- **Dark only**: `INFOPLIST_KEY_UIUserInterfaceStyle = Dark` and `.preferredColorScheme(.dark)` (`BabyTabs/BabyTabsApp.swift:81`). There is no light palette (`Theme.swift:6`).
- **Night theme**: Ultra-Dim Night Mode (black, amber text), on now or on a schedule, per iPhone (`Theme.swift:90-135`).
- **Languages**: `en` is the catalog source, and `en` and `sv` each have 671 keys (`BabyTabs/Localizable.xcstrings`). **Swedish is the default** until the user picks (`Core/LanguageSetting.swift`, `defaultCode = "sv"`). The language is picked in onboarding and under Settings › Account and applies at once through `\.locale`.
- **Time**: days and clock times are in `Europe/Stockholm` unless *Follow device timezone* is on (`docs/architecture.md` §3).
- **Widget extension** (`BabyTabsWidgets/SleepLiveActivityWidget.swift`): only the sleep Live Activity, on the Lock Screen, in the Dynamic Island and in the Watch Smart Stack (`.small`). No Home Screen widgets.

## 2. Tokens

All tokens are in `BabyTabs/Theme/Theme.swift`. The names follow a retired PWA's CSS variables.

### Colors: `Theme.Colors` (`Theme.swift:8-55`)
| Token | Value | Role |
|---|---|---|
| `bg` / `surface` / `surfaceAlt` | `#15171a` / `#1e2124` / `#262a2e` | screen / cards, list rows, fields / Today cards |
| `divider` | white @ 8% | separators |
| `textPrimary` / `Secondary` / `Tertiary` / `Disabled` | `#f3f2ef` / `#9ba0a6` / `#787d82` / `#565b60` | text levels |
| `sage` (+`sageTextOn #12201a`, `sageDark #5f8a79`, tints @12%/35%) | `#8fb8a8` | brand accent: primary button, toggles, links, spinners |
| `peach` (+`TextOn`, tints) | `#e3a072` | legacy secondary accent (2 uses) |
| `danger` (+bg @12%, border @40%) | `#c9776b` | errors, destructive actions |
| `warning` (+bg, border) | `#d6a94a` | late vitamin D dose (amber row) |
| `offlineText` | `#e0b3ac` | PWA offline banner (unused) |
| `diaperPee` / `diaperPoop` | `#8aa6d9` / `#a9865f` | diaper option dots (`DiaperGlyph`) |
| `lavender` (+tint) | `#c99bd6` | 2 uses |

**Per event kind** (`Theme.swift:46-54`, mapped in `EventKind.tint` at `Screens/TodayComponents.swift:25`). The badge behind each icon is `tint` @16%.
| Kind | Token | Value | SF Symbol |
|---|---|---|---|
| Sleep | `sleep` (night bars: `sleepNight #5c61c4`) | `#8f94f0` | `moon.zzz` |
| Breastfeed | `breastfeed` | `#f29e61` | custom `breastfeed.symbolset` |
| Bottle | `bottle` | `#ebc46b` | `waterbottle` |
| Diaper | `diaper` | `#61c4c2` | custom `diaper.symbolset` |
| Vitamin D | `vitaminD` | `#e885a8` | `sun.max` |

**Ultra-Dim** (`UltraDim`, `Theme.swift:91-97`): `amber #e0a060` (also @60% and @35%), `fill #0f0d0a`, `fillAlt #16120d`, `bg` pure black. In this mode every kind tint becomes `amberDim`.
**`Palette`** (`\.palette`, `Theme.swift:101-139`) switches between `.standard` and `.ultraDim`. Only Today, the sleep sheets (running, past) and Sounds read it. Every other screen reads `Theme.Colors` directly.

### Type: `Theme.Fonts` (`Theme.swift:58-74`)
SF Pro on system text styles, so Dynamic Type works.
`screenTitle` title2 bold · `hero` title3 bold · `cardTitle` headline · `body`/`button` body semibold · `secondary` subheadline medium · `tileValue` subheadline semibold · `row` subheadline · `caption` footnote medium · `rowTime` footnote · `meta` caption2 · `micro` caption bold, uppercase · `tileLabel` caption2 bold, uppercase and tracked.
Uses in `Screens/`: `secondary` 37, `caption` 26, `cardTitle` 13, `meta` 10, the rest 6 or fewer.

### Radius, spacing, motion, haptics
- **Radius** (`Theme.swift:76-81`): `card 24`, `tile 18`, `field 16`, pills `Capsule()`.
- **Spacing** (`Theme.swift:83-87`): `screenHorizontal 20`, `cardStack 16`, `gridGap 10`.
- **Motion**: no tokens. There is one `withAnimation` (`Screens/EditEventViews.swift:45`). Elsewhere it is system defaults: sheet detents, `.fittedSheet()` (`Screens/LogViews.swift:110`), glass. UI tests turn animations off.
- **Haptics** (`.sensoryFeedback`): success/error on sleep start or stop (`Screens/TodayView.swift:180`), success on Saved (`Screens/LogViews.swift:46`), selection on chips and the Sleep track press (`Screens/SleepCard.swift:190`), error on a failed save.

### Literals instead of tokens (counted with `rg` over `BabyTabs/Screens/`)
- **Radius**: `Theme.Radius` is used 7 times and literals 42 times. `cornerRadius: 16` appears 23 times, `14` 5 times, `18` 4 times, plus 2–10. Today's cards are 16 on `surfaceAlt` (`Screens/SleepCard.swift:32-34`, `Screens/TodayComponents.swift:57`), while Charts cards are `Radius.card` 24 on `surface` (`Screens/ChartsViews.swift:108`). `Radius.tile` is never used.
- **Spacing**: `Theme.Spacing` is used 2 times. Today pads 16 (`Screens/TodayView.swift:76`), onboarding `screenLayout()` pads 22 (`Screens/Components.swift:125`), `clearRow` pads 20, and the token is 20. `cardStack` and `gridGap` are never used. There are about 150 literal `spacing:` values and about 110 literal paddings.
- **Fonts**: 17 `.font(.system(size:))` and about 60 raw text styles (`.footnote`, `.caption2`, …) next to `Theme.Fonts`. Today's header uses `.title2.weight(.bold)` rather than `screenTitle` (`Screens/TodayView.swift:316`). `tileLabel` is never used.
- **Unused colors**: `sageDark`, `sageTint*`, `peachTextOn`, `peachTint*`, `danger{Bg,Border}`, `warningBorder`, `offlineText`, `lavenderTintBg`.
- **Widget**: it copies `sleep` and `bg` as `SleepColors` (the `bg` copy is named `surface`) and uses `.white` @60% for secondary text (`BabyTabsWidgets/SleepLiveActivityWidget.swift:56-60`).

## 3. Component inventory

| Component | File | Purpose |
|---|---|---|
| `PrimaryButtonStyle` | `Screens/Components.swift` | Full-width capsule button: sage, or the kind's tint in log sheets |
| `TextActionStyle` | `Screens/Components.swift` | Link-style text button (sage, or tertiary when `muted`) |
| `PendingLabel` | `Screens/Components.swift` | Button label that swaps to a spinner without resizing |
| `ScreenHeader` | `Screens/Components.swift` | Title plus optional subtitle (onboarding) |
| `GroupedList` | `Screens/Components.swift` | Inset-grouped `List` on `bg`, with rows on `surface` (Settings, onboarding) |
| `ErrorText` | `Screens/Components.swift` | Message of a `FlowError`, in `danger` |
| `.clearRow()` `.fieldBackground()` `.screenLayout()` | `Screens/Components.swift` | List row without a card; text field on `surface`; onboarding frame |
| `BottomAction` | `Screens/OnboardingViews.swift` | Call to action pinned above the keyboard or bottom edge |
| `SleepCard` (+`SleepTrackView`) | `Screens/SleepCard.swift` | Today: current stretch, track to the predicted window, 3 stats; press-and-hold explains |
| `StatusList` | `Screens/TodayComponents.swift` | Read-only card with one row per kind: last event, time since, day total in the kind's color |
| `TimelineList` | `Screens/TodayComponents.swift` | Day's events on a rail, newest first. Tap edits, long-press deletes, nearby sleeps grouped |
| `QuickActionBar` | `Screens/TodayComponents.swift` | Glass capsule with one button per kind. Sleep and vitamin D log in one tap; Sleep long-press menu |
| `DaySwitcher` / `DevelopmentLine` | `Screens/TodayView.swift` (private) | Day header with ‹ ›; one-line development note that opens Development |
| `SheetHeader` | `Screens/LogViews.swift` | Sheet title row: kind icon in a tinted circle, title, subtitle |
| `SavedConfirmationView` | `Screens/LogViews.swift` | "Saved" state that closes itself after about 1 s |
| `.fittedSheet()` | `Screens/LogViews.swift` | Sheet sized to its content, with a drag indicator |
| `DiaperGlyph` / `NightSleepToggle` | `Screens/LogViews.swift` | Diaper option dot / switch between night sleep and nap |
| `TimeField` | `Screens/EditEventViews.swift` | Date and time row in Stockholm time, to the minute |
| `.deleteConfirmation()` | `Screens/EditEventViews.swift` | "Delete this event?" alert |
| `SegmentEditor` | `Screens/SegmentEditorView.swift` | Breastfeed segments (side, start, end) with live validation |
| `BreastStartButtons` | `Screens/BreastfeedViews.swift` | Suggested side first and filled, then the other side |
| `DayStrip` | `Screens/SleepPlanViews.swift` | 24 h strip: logged sleep solid, predictions dashed, a now cursor |
| `SoundsRow` / `SoundPlayButton` | `Screens/SoundsViews.swift` | Compact sound row and round play/pause in the sleep tint |
| `BabyFormFields` | `Screens/AddBabyView.swift` | Name, birth date, due date, avatar color (onboarding and Settings) |
| `InitialAvatar` | `Screens/SettingsViews.swift` | Round avatar with an initial, `?` without a name |
| `ImportBackupButton` | `Screens/ImportBackupViews.swift` | Pick a JSON backup, preview counts, import |

## 4. Screen and navigation map

There is no tab bar. Today is the hub: one `NavigationStack` with a hidden nav bar (`Screens/TodayView.swift`). `RootView` switches on `session.screen`.
```
Launch spinner → [no name] NameView (name + language) → [no baby] AddBabyView (+ Import backup) → Today
StorageRecoveryView replaces the app if the store fails to open (Retry only)
Today (scroll; QuickActionBar pinned to the bottom safe area)
├─ Header: greeting, baby name (Menu to switch babies when there are 2+), age; glass buttons:
│   ├─ Sounds (waveform) ─────────────── sheet: SoundsSheet
│   ├─ Trends (chart icon) ───────────── push: Charts [Weight | Breastfeeding | Sleep segmented]
│   │                                         ├─ + (Weight tab) → sheet LogWeightView
│   │                                         └─ tap a weight → sheet EditWeightView
│   └─ Account (person icon) ─────────── push: Settings
│        ├─ identity · Account (name, language) · Household · Babies (list → Add/Edit baby)
│        ├─ Reminders section (nap, bedtime, vitamin D)
│        └─ Display & time (Ultra-Dim now / on a schedule, from/to, Follow device timezone)
│        Household: iCloud sync status, Invite (system CKShare sheet), What we track,
│                   Import backup, Delete or Leave household (alerts)
├─ DevelopmentLine ────────────────────── push: Development (Now / Coming up / Earlier, leap marks)
├─ SleepCard ─ tap ────────────────────── sheet (.large): SleepPlanSheet | running: RunningSleepView
├─ StatusList (read only)
├─ DaySwitcher ‹ › + TimelineList ─ tap ─ sheet: EditEventSheet; long-press → Delete; running row → drawer
└─ QuickActionBar
    Sleep: one tap starts (or opens the running drawer); long-press: Start now / Started 10m ago / Log past sleep
    Feed → FeedSheet (breast start → running session in the same sheet) · Bottle → BottleView
    Diaper → DiaperView (one tap saves) · Vitamin D: one tap logs
```
Only one sheet is open at a time (`TodayView.swift:140-157`). Live Activity and reminder taps deep-link to Today for that baby.

## 5. Voice and tone

- Calm, plain and reassuring. Short labels in sentence case. No exclamation marks except `Copied!`, which is unused. No emoji. Never alarmist, even in warnings.
- The user is a parent at night. Reminders suggest, they don't nag ("when it suits you"). Development notes are warm, observational and normalizing, and cite 1177 (the Swedish public health guide) for ranges.
- It says "your partner" in onboarding, but "caregivers" in Settings and sharing.
- Swedish is a full peer of English, not a literal translation. Layouts must fit Swedish at large text sizes (`Legend` wraps for this, `Screens/ChartsViews.swift:501`).
- Examples (en): "Bedtime is usually around %1$@–%2$@. Time to dim the lights." · "%@ daily vitamin D, when it suits you." · "This appears next to things you log, so your partner knows who did what." · "Comparing is the least useful thing available." (12-month note)

## 6. Known UX debt (all evidenced)

- **Two night windows**: night sleep is hard-coded to 22:00–05:00 (`Packages/BabyTabsCore/Sources/BabyTabsCore/NightSleepRule.swift:6-38`), while Ultra-Dim defaults to 22:00–06:00 (`Packages/BabyTabsCore/Sources/BabyTabsCore/NightMode.swift:11-12`). Neither is tied to the baby's actual bedtime. A parent's per-sleep Night toggle is the only override.
- **Ultra-Dim covers only part of a night session**: Feed, Bottle, Diaper, Edit event, Sleep plan and every pushed screen stay on the bright standard palette (`Screens/TodayView.swift:107`, `130`; "spec D1"). A 3 a.m. diaper or feed log flashes the normal theme.
- **Card style varies**: Today cards are radius 16 on `surfaceAlt`, Charts cards radius 24 on `surface`, and log tiles 16 or 18 (see §2 Literals).
- **Inconsistent screen margins**: 16 (Today), 20 (token, list rows), 22 (onboarding).
- **One feature, two names**: the header button is labelled "Trends" (`Screens/TodayView.swift:304`) and opens a screen titled "Charts" (`Screens/ChartsViews.swift:51`).
- **Dead references in tokens**: `Theme.swift:4-5` cites `frontend/…` handoff and CSS files that are no longer in the repo. Several tokens are unused (§2).
- **Stale copy**: about 41 non-interpolated catalog keys from the retired server/PWA are not referenced in Swift ("Sign in to BabyTabs", "Rotate code", "BabyTabs runs on your home network…"). This was found by heuristic `rg`, so verify before deleting. Settings › Household still shows "Moving from the BabyTabs server?…" (`Screens/SettingsViews.swift:281`).
- **No motion language**: nothing in the app defines animation tokens or checks Reduce Motion.
- **Leftover iPad config**: the app is iPhone-only, but iPad orientation keys remain in `project.pbxproj`. iPhone landscape is allowed but has not been designed for.
- **Default language is `sv`** regardless of device locale; English-speaking first-time users see Swedish until they pick in onboarding (`Core/LanguageSetting.swift`).

## Decided, not yet built (owner, 2026-12-20)
- **Card radius 16** everywhere (Today and Charts), and a **screen margin of 16** on every screen, both as tokens (SWF-116).
- The charts screen is called **Trends**, in both the header button and the screen title (SWF-116).
- Ultra-Dim's schedule **defaults to the baby's night window** (SWF-114), so there is one idea of "night".
- Ultra-Dim covers every screen (SWF-115).
Each implementing PR updates §2 and §6 above and deletes its line here.

## Related
- `docs/architecture.md` covers the modules and domain rules. `AGENTS.md` covers the test charter and SwiftUI gotchas: `clearRow`, custom symbols, `\.palette`.
- `Mockups/` is a separate Xcode project (`BabyTabsMockups.xcodeproj`), not part of the app build. It holds directions A′, B′, C′ and D for Today, Breastfeed and Charts, plus the "Sleep Refresh" set S, 13 screens that served as the visual contract for the sleep work. `Mockups/scripts/capture.sh` regenerates the PNGs.
