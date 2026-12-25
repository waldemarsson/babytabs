# DESIGN.md — BabyTabs

The design as shipped, for design and UX work. Paths are relative to `ios/` unless they start with `docs/`.
Visual direction "D" (B′ × C′) won the mockup exploration in `Mockups/` (see `Mockups/README.md`).

## 1. Platforms

- **iOS 27.0+**: `IPHONEOS_DEPLOYMENT_TARGET = 27.0` (`BabyTabs.xcodeproj/project.pbxproj`). Uses Liquid Glass (`glassEffect`, `.buttonStyle(.glass)`).
- **iPhone only**: `TARGETED_DEVICE_FAMILY = 1` on every target. Portrait plus both landscape orientations on iPhone (`INFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone`).
- **Dark only**: `INFOPLIST_KEY_UIUserInterfaceStyle = Dark` and `.preferredColorScheme(.dark)` (`BabyTabs/BabyTabsApp.swift:81`). There is no light palette (`Theme.swift:3`).
- **Night theme**: Ultra-Dim Night Mode (black, amber text), on now or on a schedule, per iPhone (`Theme/Palette.swift`). The schedule follows the selected baby's night window unless the iPhone sets its own times (SWF-114).
- **Languages**: `en` is the catalog source, and `en` and `sv` each have 761 keys (`BabyTabs/Localizable.xcstrings`). **Swedish is the default** until the user picks (`Core/LanguageSetting.swift`, `defaultCode = "sv"`). The language is picked in onboarding and under Settings › Account and applies at once through `\.locale`.
- **Time**: days and clock times are in `Europe/Stockholm` unless *Follow device timezone* is on (`docs/architecture.md` §3). Always 24-hour, whatever the iPhone's region or 12/24-hour setting; every time picker gets that from `.appTimePicker()`.
- **Widget extension** (`BabyTabsWidgets/SleepLiveActivityWidget.swift`): only the sleep Live Activity, on the Lock Screen, in the Dynamic Island and in the Watch Smart Stack (`.small`). No Home Screen widgets.

## 2. Tokens

All tokens are in `BabyTabs/Theme/Theme.swift`, which imports only SwiftUI so the widget extension compiles it too. `UltraDim` and `Palette` are in `BabyTabs/Theme/Palette.swift`. The names follow a retired PWA's CSS variables.

### Colors: `Theme.Colors` (`Theme.swift:6-41`)
| Token | Value | Role |
|---|---|---|
| `bg` / `surface` / `surfaceAlt` | `#15171a` / `#1e2124` / `#262a2e` | screen / cards, list rows, fields / Today cards |
| `divider` | white @ 8% | separators |
| `textPrimary` / `Secondary` / `Tertiary` / `Disabled` | `#f3f2ef` / `#9ba0a6` / `#787d82` / `#565b60` | text levels |
| `sage` (+`sageTextOn #12201a`) | `#8fb8a8` | brand accent: primary button, toggles, links, spinners |
| `peach` | `#e3a072` | legacy secondary accent (2 uses) |
| `danger` | `#c9776b` | errors, destructive actions |
| `warning` (+bg @12%) | `#d6a94a` | late vitamin D dose (amber row) |
| `diaperPee` / `diaperPoop` | `#8aa6d9` / `#a9865f` | diaper option dots (`DiaperGlyph`) |
| `lavender` | `#c99bd6` | 2 uses |

**Per event kind** (`Theme.swift:32-40`, mapped in `EventKind.tint` at `Screens/TodayComponents.swift:25`). The badge behind each icon is `tint` @16%.
| Kind | Token | Value | SF Symbol |
|---|---|---|---|
| Sleep | `sleep` (night bars: `sleepNight #5c61c4`) | `#8f94f0` | `moon.zzz` |
| Breastfeed | `breastfeed` | `#f29e61` | custom `breastfeed.symbolset` |
| Bottle | `bottle` | `#ebc46b` | `waterbottle` |
| Diaper | `diaper` | `#61c4c2` | custom `diaper.symbolset` |
| Vitamin D | `vitaminD` | `#e885a8` | `sun.max` |

**Ultra-Dim** (`UltraDim`, `Palette.swift`): `amber #e0a060` (also `amberDim` @70% and `amberFaint` @35%), `amberDeep #7a532c` (the second tone of a pair, 3:1 from `amber`), `fill #0f0d0a`, `fillElevated #1a1510` (nested in a `fill` card), `bg` pure black. In this mode every kind tint becomes `amberDim`; two-tone pairs (night vs nap, pee vs poop) use `amberDeep` vs `amber`. `amberDim` text and black-on-`amberDim` buttons measure ≥ 4.7:1 (WCAG AA, `BabyTabsTests/PaletteTests.swift`).
**`Palette`** (`\.palette`, `Palette.swift`) switches between `.standard` and `.ultraDim` and covers the whole app: Today, every sheet and pushed screen, onboarding and storage recovery (SWF-115). Screens read colors only from it (`tint(kind)`, `badge(kind)`, `surfaceNested`, `onSage`, `peach`, `sleepNight`/`sleepNap`, `diaperPee`/`diaperPoop`); only `EventKind.tint`, `AvatarColor.color`, widgets, Live Activities and the Debug widget gallery read `Theme.Colors`. Pushed screens set their title with `.paletteNavigationTitle(_:)`, which in Ultra-Dim draws an inline amber title on a black bar. System controls (date picker internals, segmented picker, share sheet, file importer, alerts, menus) stay system dark with `.tint`.

### Type: `Theme.Fonts` (`Theme.swift:44-62`)
SF Pro on system text styles, so Dynamic Type works.
`screenTitle` title2 bold · `hero` title3 bold · `cardTitle` headline · `body`/`button` body semibold · `secondary` subheadline medium · `tileValue` subheadline semibold · `row` subheadline · `caption` footnote medium · `rowTime` footnote · `meta` caption2 · `micro` caption bold, uppercase · `note` caption (12 pt helper notes, track labels) · `timer` largeTitle bold (running timer).
Every `Text` in `Screens/` takes its font from a token, adding `.weight(…)` where a view needs another weight (`Theme.Fonts.meta.weight(.bold)`). Uses in `Screens/`: `secondary` 37, `caption` 27, `meta` 21, `cardTitle` 16, `rowTime` 14, `row` 12, `tileValue` 9, the rest 6 or fewer.

### Radius, spacing, motion, haptics
- **Radius** (`Theme.swift:64-68`): `card 16` for every card, tile and banner (Today, Trends, sheets, widget toggle), `field 16`, pills `Capsule()`.
- **Spacing** (`Theme.swift:70-72`): `screenHorizontal 16`, the side margin of every screen and sheet: Today, Trends, `.fittedSheet()`, the Sleep plan and `BottomAction`. `GroupedList` (`.insetGrouped`) already insets its sections 16 pt, and `clearRow` keeps a 20 pt text inset inside it so titles line up with the section headers.
- **Motion**: no tokens. The one `withAnimation` (`Screens/EditEventViews.swift:52`) is skipped when Reduce Motion is on (`accessibilityReduceMotion`); new animations must do the same. Elsewhere it is system defaults: sheet detents, `.fittedSheet()` (`Screens/LogViews.swift:120`), glass. UI tests turn animations off.
- **Haptics** (`.sensoryFeedback`): success/error on sleep start or stop (`Screens/TodayView.swift:228`), success on Saved (`Screens/LogViews.swift:46`), selection on chips and the Sleep track press (`Screens/SleepCard.swift:193`), error on a failed save.

### Literals left on purpose (counted with `rg` over `BabyTabs/Screens/`)
- **Radius**: `Theme.Radius` is used 39 times. The 13 literals are micro elements (2–10 pt: chart bars, legend swatches, DayStrip, the Sleep track callout, the Reminders icon badge) and the Debug widget gallery's bezel (18/22).
- **Spacing**: no literal screen or sheet side margin is left. Inner paddings of cards and pills stay literal (about 150 `spacing:` values and about 110 paddings).
- **Fonts**: the 17 `.font(.system(size:))` and 13 raw text styles left are on fixed-frame icons, `InitialAvatar` and the avatar initial in `AddBabyView`; chart axis labels stay 10 pt (`axisLabel()`).
- **Widget**: `SleepLiveActivityWidget`, `SleepStatusWidgetView` and the Debug widget gallery read `Theme.Colors` directly; `Theme/Theme.swift` is a member of `BabyTabsWidgets` (`project.pbxproj`, `membershipExceptions`).

## 3. Component inventory

| Component | File | Purpose |
|---|---|---|
| `PrimaryButtonStyle` | `Screens/Components.swift` | Full-width capsule button: sage, or the kind's tint in log sheets |
| `TextActionStyle` | `Screens/Components.swift` | Link-style text button (sage, or tertiary when `muted`) |
| `PendingLabel` | `Screens/Components.swift` | Button label that swaps to a spinner without resizing |
| `ScreenHeader` | `Screens/Components.swift` | Title plus optional subtitle (onboarding) |
| `GroupedList` | `Screens/Components.swift` | Inset-grouped `List` on `bg`, with rows on `surface` (Settings, onboarding) |
| `SummaryRow` | `Screens/Components.swift` | Top row of the edit sheets: what it is, its length in large type, a trailing detail ("L10/R8") |
| `.appTimePicker()` | `Screens/Components.swift` | Every `DatePicker`: the app's language and time zone, 24-hour clock |
| `ErrorText` | `Screens/Components.swift` | Message of a `FlowError`, in `danger` |
| `.clearRow()` `.fieldBackground()` | `Screens/Components.swift` | List row without a card; text field on `surface` |
| `BottomAction` | `Screens/OnboardingViews.swift` | Call to action pinned above the keyboard or bottom edge |
| `SleepCard` (+`SleepTrackView`) | `Screens/SleepCard.swift` | Today: current stretch, track to the predicted window, 3 stats (Last night · naps · Since bedtime; while the night goes on Tonight · Wakings · Longest stretch); press-and-hold explains |
| `StatusList` | `Screens/TodayComponents.swift` | Read-only card with one row per kind: last event, time since, day total in the kind's color |
| `TimelineList` | `Screens/TodayComponents.swift` | Day's events on a rail, newest first. Tap edits, long-press deletes, nearby sleeps grouped |
| `QuickActionBar` | `Screens/TodayComponents.swift` | Glass capsule with one button per kind. Sleep and vitamin D log in one tap; Sleep long-press menu |
| `DaySwitcher` / `DevelopmentLine` | `Screens/TodayView.swift` (private) | Day header with ‹ ›; one-line development note that opens Development |
| `SheetHeader` | `Screens/LogViews.swift` | Sheet title row: kind icon in a tinted circle, title, subtitle |
| `SavedConfirmationView` | `Screens/LogViews.swift` | "Saved" state that closes itself after about 1 s |
| `.fittedSheet()` | `Screens/LogViews.swift` | Sheet sized to its content, with a drag indicator. Scrolls only when the content is taller than the screen (large text) |
| `LogTimeRow` | `Screens/LogViews.swift` (private) | "Now, 12:00" in Log bottle and Log diaper; opens a wheel from the birth date to now. Left alone, the event gets the moment of saving |
| `DiaperGlyph` / `NightSleepToggle` | `Screens/LogViews.swift` | Diaper option dot / switch between night sleep and nap |
| `TimeField` | `Screens/EditEventViews.swift` | Date and time row, to the minute; stops at the limits it is given |
| `BottlePresets` / `EditSectionTitle` | `Screens/EditEventViews.swift` | Preset amounts, the selected one filled in the kind's tint / title above a group ("Amount", "Sides") |
| `SleepFields` / `NoteSection` | `Screens/EditEventViews.swift` | Summary, two times and the Night switch, shared by Edit sleep and Log past sleep / note row that opens a field |
| `.deleteConfirmation()` | `Screens/EditEventViews.swift` | "Delete this event?" alert |
| `SegmentEditor` | `Screens/SegmentEditorView.swift` | Summary and one row per side ("Left 12:29–12:39 10 min"). Tap a row to edit side, start and end, swipe to remove it, "Add a side"; live validation. The copy says *side*, never *segment* |
| `BreastStartButtons` | `Screens/BreastfeedViews.swift` | Suggested side first and filled, then the other side |
| `DayStrip` | `Screens/SleepPlanViews.swift` | 24 h strip: logged sleep solid, predictions dashed, a now cursor |
| `SoundsRow` / `SoundPlayButton` | `Screens/SoundsViews.swift` | Compact sound row and round play/pause in the sleep tint |
| `MonitorBanner` / `MonitorRow` | `Screens/MonitorComponents.swift` | Baby monitor status on Today (absent when nothing runs) and in the running-sleep drawer; both open the monitor |
| `RoomLevelMeter` | `Screens/MonitorComponents.swift` | Room level with the trigger mark of the chosen sensitivity |
| `MonitorNotice` | `Screens/MonitorComponents.swift` | Calm warning or refused permission, with a Settings link when that helps |
| `HeadlineView` / `TrendsTiles` | `Screens/ChartsViews.swift` (private) | Trends: the sentence a page starts with, neutral in words and color / its figures, three across |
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
│   ├─ Baby monitor (microphone) ─────── sheet: MonitorSheet (role picker → parent station, or start baby station)
│   │                                         └─ baby station → full screen: BabyStationView (always Ultra-Dim)
│   ├─ Sounds (waveform) ─────────────── sheet: SoundsSheet (off while this iPhone is the baby station)
│   ├─ Trends (chart icon) ───────────── push: Trends [Sleep | Breastfeeding | Weight segmented], opens on Sleep
│   │                                         ├─ each page: its sentence, one range 7/14/30/90 days (not Weight), chart, tiles or list
│   │                                         ├─ + (Weight page) → sheet LogWeightView
│   │                                         └─ tap a weight → sheet EditWeightView
│   └─ Account (person icon) ─────────── push: Settings
│        ├─ identity · Account (name, language) · Household · Babies (list → Add/Edit baby, night window)
│        ├─ Reminders section (nap, bedtime, vitamin D)
│        └─ Display & time (Ultra-Dim now / on a schedule following the baby's night window or own from/to, Follow device timezone)
│        Household: iCloud sync status, Invite (system CKShare sheet), What we track,
│                   Import backup, Delete or Leave household (alerts)
├─ MonitorBanner (only while monitoring) ─ sheet: MonitorSheet, or BabyStationView on the baby station
├─ DevelopmentLine ────────────────────── push: Development (Now / Coming up / Earlier, leap marks)
├─ SleepCard ─ tap ────────────────────── sheet (.large): SleepPlanSheet | running: RunningSleepView
├─ StatusList (read only)
├─ DaySwitcher ‹ › + TimelineList ─ tap ─ sheet: EditEventSheet (bottle and diaper: Time first); long-press → Delete; running row → drawer
└─ QuickActionBar
    Sleep: one tap starts (or opens the running drawer); long-press: Start now / Started 10m ago / Log past sleep → PastSleepView (Edit sleep's layout, no Delete)
    Feed → FeedSheet (breast start → running session in the same sheet) · Bottle → BottleView
    Bottle and Diaper have a Time row: now, or any time back to the birth date
    Diaper → DiaperView (one tap saves) · Vitamin D: one tap logs
```
Only one sheet is open at a time (`TodayView.swift:103-131`). Reminder taps deep-link to Today for that baby; Live Activity and sleep widget taps outside their button do too, with the running-sleep drawer open while a sleep runs; a baby monitor notification opens MonitorSheet.

## 5. Voice and tone

- Calm, plain and reassuring. Short labels in sentence case. No exclamation marks except `Copied!`, which is unused. No emoji. Never alarmist, even in warnings.
- The user is a parent at night. Reminders suggest, they don't nag ("when it suits you"). Development notes are warm, observational and normalizing, and cite 1177 (the Swedish public health guide) for ranges.
- It says "your partner" in onboarding, but "caregivers" in Settings and sharing.
- Swedish is a full peer of English, not a literal translation. Layouts must fit Swedish at large text sizes (`Legend` wraps for this, `Screens/ChartsViews.swift:511`).
- Examples (en): "Bedtime is usually around %1$@–%2$@. Time to dim the lights." · "%@ daily vitamin D, when it suits you." · "This appears next to things you log, so your partner knows who did what." · "Comparing is the least useful thing available." (12-month note)

## 6. Known UX debt (all evidenced)

- **Stale copy**: about 41 non-interpolated catalog keys from the retired server/PWA are not referenced in Swift ("Sign in to BabyTabs", "Rotate code", "BabyTabs runs on your home network…"). This was found by heuristic `rg`, so verify before deleting. Settings › Household still shows "Moving from the BabyTabs server?…" (`Screens/SettingsViews.swift:281`).
- **No motion language**: there are no animation tokens. The one animation checks Reduce Motion (§2).
- **Leftover iPad config**: the app is iPhone-only, but iPad orientation keys remain in `project.pbxproj`. iPhone landscape is allowed but has not been designed for.
- **Default language is `sv`** regardless of device locale; English-speaking first-time users see Swedish until they pick in onboarding (`Core/LanguageSetting.swift`).

## Related
- `docs/architecture.md` covers the modules and domain rules. `AGENTS.md` covers the test charter and SwiftUI gotchas: `clearRow`, custom symbols, `\.palette`.
- `Mockups/` is a separate Xcode project (`BabyTabsMockups.xcodeproj`), not part of the app build. It holds directions A′, B′, C′ and D for Today, Breastfeed and Charts, plus the "Sleep Refresh" set S, 13 screens that served as the visual contract for the sleep work. `Mockups/scripts/capture.sh` regenerates the PNGs.
