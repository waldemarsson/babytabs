# DESIGN.md — BabyTabs

The design as shipped, for design and UX work. Paths are relative to `ios/` unless they start with `docs/`.
Visual direction "D" (B′ × C′) won the mockup exploration in `Mockups/` (see `Mockups/README.md`).

## 1. Platforms

- **iOS 18.0+**, widgets and Live Activities iOS 27.0+: `IPHONEOS_DEPLOYMENT_TARGET` (`BabyTabs.xcodeproj/project.pbxproj`). Today's two header buttons use Liquid Glass (`.buttonStyle(.glass)`) from iOS 26 and `.ultraThinMaterial` before it.
- **iPhone only**: `TARGETED_DEVICE_FAMILY = 1` on every target. Portrait plus both landscape orientations on iPhone (`INFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone`).
- **Dark only**: `INFOPLIST_KEY_UIUserInterfaceStyle = Dark` and `.preferredColorScheme(.dark)` (`BabyTabs/BabyTabsApp.swift:81`). There is no light palette (`Theme.swift:3`).
- **Night theme**: *Night mode* in the app, Ultra-Dim in the code (black, amber text), per iPhone (`Theme/Palette.swift`). One choice: Off, Always on or At night (SWF-183). At night follows the selected baby's night window unless the iPhone sets its own times (SWF-114).
- **Languages**: `en` is the catalog source, and `en` and `sv` each have 787 keys (`BabyTabs/Localizable.xcstrings`). **A new iPhone starts in the first language of its own list that the app has**, English without any; an app set up before that rule without a saved language stays Swedish (`Core/LanguageSetting.swift`, SWF-182). Widgets follow the same rule. Continue on Welcome saves the language; it is changed there and under Settings › Your name and language and applies at once through `\.locale`.
- **Time**: days and clock times are in `Europe/Stockholm` unless Settings › Time zone is *Same as iPhone* (`docs/architecture.md` §3). Always 24-hour, whatever the iPhone's region or 12/24-hour setting; every time picker gets that from `.appTimePicker()`.
- **Widget extension** (`BabyTabsWidgets/SleepLiveActivityWidget.swift`): only the sleep Live Activity, on the Lock Screen, in the Dynamic Island and in the Watch Smart Stack (`.small`). No Home Screen widgets.

## 2. Tokens

All tokens are in `BabyTabs/Theme/Theme.swift`, which imports only SwiftUI so the widget extension compiles it too. `UltraDim` and `Palette` are in `BabyTabs/Theme/Palette.swift`. The names follow a retired PWA's CSS variables.

### Colors: `Theme.Colors` (`Theme.swift:6-41`)
| Token | Value | Role |
|---|---|---|
| `bg` / `surface` / `surfaceAlt` | `#15171a` / `#1e2124` / `#262a2e` | screen / cards, list rows, fields / Today cards |
| `divider` | white @ 8% | separators |
| `textPrimary` / `Secondary` / `Tertiary` / `Disabled` | `#f3f2ef` / `#9ba0a6` / `#8d9298` / `#565b60` | text levels (`Primary`, `Secondary` and `Tertiary` reach 4.5:1 on `surfaceAlt` and `bg`) |
| `sage` (+`sageTextOn #12201a`) | `#8fb8a8` | brand accent: primary button, toggles, links, spinners |
| `peach` | `#e3a072` | legacy secondary accent (2 uses) |
| `danger` | `#c9776b` | errors, destructive actions |
| `warning` (+bg @12%) | `#d6a94a` | late vitamin D dose (amber row) |
| `sleepCard` / `onSleepCard` | `#34375c` / `#d0d2f5` | Sleep card while the baby sleeps / secondary text on it |
| `monitorSound` / `onMonitorSound` | `#24443a` / `#c4ddd3` | Monitor strip with sound in the room / its second line |
| `monitorLost` / `onMonitorLost` | `#5a2f2a` / `#f0d3ce` | Monitor strip when the room can't be heard / its second line |
| `diaperPee` / `diaperPoop` | `#8aa6d9` / `#a9865f` | diaper option dots (`DiaperGlyph`) |
| `lavender` | `#c99bd6` | 2 uses |

**Per event kind** (`Theme.swift:32-40`, mapped in `EventKind.tint` at `Screens/TodayComponents.swift:25`). The badge behind each icon is `tint` @16%.
| Kind | Token | Value | SF Symbol |
|---|---|---|---|
| Sleep | `sleep` (night bars and night timeline dots: `sleepNight #5c61c4`) | `#8f94f0` | `moon.zzz` |
| Breastfeed | `breastfeed` | `#f29e61` | custom `breastfeed.symbolset` |
| Bottle | `bottle` | `#ebc46b` | `waterbottle` |
| Solids | `solids` | `#9cc486` | `fork.knife` |
| Diaper | `diaper` | `#61c4c2` | custom `diaper.symbolset` |
| Vitamin D | `vitaminD` | `#e885a8` | `sun.max` |

The bar names kinds, not events, so three of its icons differ: Sleep is `moon` (`moon.fill` while one runs), Feed is the custom `feed.symbolset` (a bottle beside a spoon) in the breastfeed tint, and Room is the custom `crib.symbolset`. A logged breastfeed, bottle or solids keeps its own icon.
The baby monitor's strip and the iPhone in the room use the custom `babymonitor.symbolset` (SF Symbols has none).

**Ultra-Dim** (`UltraDim`, `Palette.swift`): `amber #e0a060` (also `amberDim` @70% and `amberFaint` @35%), `amberDeep #7a532c` (the second tone of a pair, 3:1 from `amber`), `fill #0f0d0a`, `fillElevated #1a1510` (nested in a `fill` card), `bg` pure black. In this mode every kind tint becomes `amberDim`; two-tone pairs (night vs nap, pee vs poop) use `amberDeep` vs `amber`. `amberDim` text and black-on-`amberDim` buttons measure ≥ 4.7:1 (WCAG AA, `BabyTabsTests/PaletteTests.swift`).
**`Palette`** (`\.palette`, `Palette.swift`) switches between `.standard` and `.ultraDim` and covers the whole app: Today, every sheet and pushed screen, onboarding and storage recovery (SWF-115). Screens read colors only from it (`tint(kind)`, `badge(kind)`, `surfaceNested`, `onSage`, `peach`, `sleepNight`/`sleepNap`, `diaperPee`/`diaperPoop`); only `EventKind.tint`, `AvatarColor.color`, widgets, Live Activities and the Debug widget gallery read `Theme.Colors`. Timeline dots are `fillElevated` with an `amberDim` icon, never a filled amber circle, and the Sleep card stays dark asleep too (`Palette.timelineDot`, `sleepCard`). The one filled amber surface with black text besides buttons is the monitor strip when the room can't be heard (`Palette.strip`). Pushed screens set their title with `.paletteNavigationTitle(_:)`, which in Ultra-Dim draws an inline amber title on a black bar. System controls (date picker internals, segmented picker, share sheet, file importer, alerts, menus) stay system dark with `.tint`.

### Type: `Theme.Fonts` (`Theme.swift:44-62`)
SF Pro on system text styles, so Dynamic Type works.
`cardValue` title bold (the Sleep card's two answers) · `screenTitle` title2 bold · `hero` title3 bold · `cardTitle` headline · `body`/`button` body semibold · `secondary` subheadline medium · `tileValue` subheadline semibold · `row` subheadline · `caption` footnote medium · `rowTime` footnote · `meta` caption2 · `micro` caption bold, uppercase · `note` caption (12 pt helper notes, track labels) · `timer` largeTitle bold (running timer).
Every `Text` in `Screens/` takes its font from a token, adding `.weight(…)` where a view needs another weight (`Theme.Fonts.meta.weight(.bold)`). Uses in `Screens/`: `secondary` 39, `caption` 33, `rowTime` 30, `tileValue` 21, `meta` 20, `cardTitle` 17, `row` 14, the rest 6 or fewer.

### Radius, spacing, motion, haptics
- **Radius** (`Theme.swift:64-68`): `card 16` for every card, tile and banner (Today, Trends, sheets, widget toggle), `field 16`, pills `Capsule()`.
- **Spacing** (`Theme.swift:70-72`): `screenHorizontal 16`, the side margin of every screen and sheet: Today, Trends, `.fittedSheet()`, the Sleep plan and `BottomAction`. `GroupedList` (`.insetGrouped`) already insets its sections 16 pt, and `clearRow` keeps a 20 pt text inset inside it so titles line up with the section headers.
- **Motion**: no tokens. The one `withAnimation` (`Screens/EditEventViews.swift:52`) is skipped when Reduce Motion is on (`accessibilityReduceMotion`); new animations must do the same. Elsewhere it is system defaults: sheet detents, `.fittedSheet()` (`Screens/LogViews.swift:120`), glass. UI tests turn animations off.
- **Haptics** (`.sensoryFeedback`): success/error on sleep start or stop (`Screens/TodayView.swift:224`), success on Saved (`Screens/LogViews.swift:46`), selection on chips, error on a failed save.

### Literals left on purpose (counted with `rg` over `BabyTabs/Screens/`)
- **Radius**: `Theme.Radius` is used 39 times. The 11 literals are micro elements (2–8 pt: chart bars, legend swatches, DayStrip) and the Debug widget gallery's bezel (18/22).
- **Spacing**: no literal screen or sheet side margin is left. Inner paddings of cards and pills stay literal (about 150 `spacing:` values and about 110 paddings).
- **Fonts**: the 17 `.font(.system(size:))` and 12 raw text styles left are on fixed-frame icons and `InitialAvatar`; chart axis labels stay 10 pt (`axisLabel()`).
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
| `NoticeStrip` | `Screens/RootView.swift` (private) | Above whatever screen is open, until closed or answered: joining a household, why it failed, the question to switch, or a monitor that lost its household. It pushes the screen down. Not an alert: UIKit drops those while a sheet closes |
| `SetupView` / `JoinHouseholdView` / `JoiningView` | `Screens/JoinViews.swift` | Join or start / how to join, with the system paste button, and what went wrong / waiting for the household (SWF-198) |
| `SleepCard` (+`FirstSleepCard`) | `Screens/SleepCard.swift` | Today's sleep in two equal columns: next nap or bedtime and time awake; asleep, time asleep and usual wake. Below them 3 stats (Night · naps · Today, which is the first two added up), day and night. See "Today" below |
| `StatusList` | `Screens/TodayComponents.swift` | Read-only card with one two-line row per kind: what happened last in words, the day's count and total on the right |
| `TimelineList` | `Screens/TodayComponents.swift` | Day's events on a rail, newest first: colored dot, words, who logged it. Tap edits, long-press deletes, nearby sleeps grouped |
| `QuickActionBar` | `Screens/TodayComponents.swift` | Docked tray along the bottom of Today: a 50 pt round button over its name for Sleep, Feed, Diaper, Vitamin D and Room. A running kind is filled in its tint and shows its time. Sleep and vitamin D log in one tap; Sleep long-press menu. See "Bar and Room" below |
| `RoomButton` | `Screens/TodayComponents.swift` | The tray's last button: lit while a sound or the monitor runs, the sound timer's minutes as its label, a dot for trouble |
| `DaySwitcher` / `DevelopmentLine` | `Screens/TodayView.swift` (private) | Day header with ‹ ›; this week's development note above the Sleep card, which opens Development (the leap wraps to a second line). Its ✕ hides it. See "Today" below |
| `SheetTitle` | `Screens/LogViews.swift` | Title of a sheet from the bar, and of the monitor's screens, in words only: "Freja is asleep" over "40 min, usually wakes around 13:55" |
| `SheetHeader` | `Screens/LogViews.swift` | Title row of the weight sheets: icon in a tinted circle, title, subtitle |
| `SavedConfirmationView` | `Screens/LogViews.swift` | "Saved" state that closes itself after about 1 s |
| `.fittedSheet()` | `Screens/LogViews.swift` | Sheet sized to its content, with a drag indicator. Scrolls only when the content is taller than the screen (large text) |
| `LogTimeRow` | `Screens/LogViews.swift` (private) | "Now, 12:00" in Feed (for the bottle and solids) and Diaper; opens a wheel from the birth date to now. Left alone, the event gets the moment of saving |
| `DiaperGlyph` / `NightSleepToggle` | `Screens/LogViews.swift` | Diaper option dot / switch between night sleep and nap |
| `TimeField` | `Screens/EditEventViews.swift` | Date and time row, to the minute; stops at the limits it is given |
| `DiaperOptions` / `NoteRow` | `Screens/EditEventViews.swift` | The seven diaper choices, small and large side by side and Dry full width / "Note … Add" on one line; Log feed, Log diaper and Edit |
| `SolidsSizes` | `Screens/EditEventViews.swift` | Taste, Small and Large in one row (in Feed a tap saves, in Edit it selects) |
| `BottlePresets` / `EditSectionTitle` | `Screens/EditEventViews.swift` | Preset amounts (in Feed a tap saves, in Edit it selects) / title above a group ("Amount", "Sides") |
| `SleepFields` / `NoteSection` | `Screens/EditEventViews.swift` | Summary, two times and the Night switch, shared by Edit sleep and Log past sleep / note row that opens a field |
| `.deleteConfirmation()` | `Screens/EditEventViews.swift` | "Delete this event?" alert |
| `SegmentEditor` | `Screens/SegmentEditorView.swift` | Summary and one row per side ("Left 12:29–12:39 10 min"). Tap a row to edit side, start and end, swipe to remove it, "Add a side"; live validation. The copy says *side*, never *segment* |
| `BreastStartButtons` | `Screens/BreastfeedViews.swift` | Suggested side first and filled, with the reason under it ("Last was left"), then the other side. Same place and height while the suggestion loads |
| `DayStrip` | `Screens/SleepPlanViews.swift` | Today 00–24, or on to the hour after a bedtime past midnight: logged sleep solid, last night's from the left edge, expected dashed, a now line, the night labelled when it fits, a clock time every 6 h |
| `SoundsCard` | `Screens/SoundsViews.swift` | Room's sounds: status, speaker, play/pause, sound, timer, volume, stop with sleep. Off, saying why, on the iPhone in the room |
| `SoundsRow` / `SoundPlayButton` | `Screens/SoundsViews.swift` | Compact sound row (opens Room) and round play/pause in the sleep tint |
| `MonitorBanner` / `MonitorRow` | `Screens/MonitorComponents.swift` | The monitor strip on Today (absent when nothing runs) / the same two lines in the running-sleep drawer, and in Room while it runs; both open the monitor. See "Baby monitor" below |
| `RoomLevelMeter` | `Screens/MonitorComponents.swift` | Room level as bars, with the line where sound starts to count |
| `MonitorNotice` | `Screens/MonitorComponents.swift` | Calm warning or refused permission, with a Settings link when that helps |
| `HeadlineView` / `TrendsTiles` | `Screens/ChartsViews.swift` (private) | Trends: the sentence a page starts with, neutral in words and color / its figures, three across |
| `BabyDateRows` | `Screens/AddBabyView.swift` | Birth date and optional due date rows ("Only if born early or late" · Add), errors below each (onboarding and Settings) |
| `BabyColorRow` | `Screens/SettingsBabyViews.swift` (private) | Four color dots, the chosen one ringed; only in Settings, a new baby is sage |
| `InitialAvatar` | `Screens/SettingsViews.swift` | Round avatar with an initial, `?` without a name; in the baby's color on Settings home |
| `SettingLabel` | `Screens/SettingsViews.swift` | A setting's name with what it means, or needs, in small text under it |
| `ChoiceRow` / `MinuteRow` | `Screens/SettingsDisplayViews.swift` | One of several choices with a sage check mark (Night mode, Time zone; private) / clock time row |

### Today: card, rows and timeline (SWF-174)
- **Sleep card colours**: neutral (`surfaceAlt`) while awake, `sleepCard` while asleep. Awake, purple marks only the label *Next nap* / *Bedtime*. The three stats use `textPrimary`.
- **Never late**: after the window the card still says when the nap was expected; no "overdue", "late" or "past the window".
- **Destination**: a tap opens the Sleep plan. Without a prediction it opens the running sleep, or nothing and shows no arrow. The card has no Start or Stop; that is the bar's job.
- **Fit**: both columns shrink together (`cardValue` → `screenTitle`), then stack at large text sizes.
- **First day**: before the first sleep the card says what to do and links to logging a sleep that already ended.
- **Words, not codes**: status rows and timeline spell things out ("Left 10 min, right 8 min", "Pee and poop"). No L10/R8, LIVE or bare counts. Solids have their note on the second line, since it says what was eaten; other notes are only in Edit.
- **Night vs nap**: a night sleep's dot is `sleepNight`, a nap's `sleep`, by the same rule as the card's totals. Pieces inside an opened group have smaller dots, not faded text.
- **Height**: the timeline starts at 530 pt or higher on an iPhone 17 while the development line is dismissed; the line adds its own height and 10 pt (`TodayLayoutUITests`).
- **Development line** (SWF-189): between the monitor strip and the Sleep card. ✕ hides it until the next note, per baby and per iPhone, with no undo. A leap that gets under way meanwhile brings it back once; one that is coming up, ends or is marked done doesn't.
- **The age is a link** to Development all the time, in the color of text links (`sage`) with an arrow, so the page stays reachable after ✕. With development tracking off it is plain `textSecondary` text.

### Bar and Room (SWF-175, SWF-196)
- **The tray** is flat `surface`, opaque and without glass day and night, from edge to edge and down behind the home indicator. 26 pt top corners, a `divider` hairline on top and, by day only, a soft shadow. The page ends above it.
- **Buttons, not tabs**: each is a 50 pt circle in the kind's 16% badge fill with its icon in the tint and its name below. Room's is grey (`surfaceNested`). In Night mode icons and names are `amberDim`.
- **One tap** starts a sleep, gives vitamin D, or opens Feed or Diaper. In those sheets one more tap saves: an amount, a size, a diaper, a side. Only "Other amount" has a Save.
- **Running**: the circle fills in the kind's tint with a `bg` icon and, by day, a faint ring. The name gives way to the elapsed time in the tint (`amber` in Night mode): "40 min", "2h 10m". Feed's time is the whole feed, both sides, as on its timeline row; paused, it stays filled and the time stands still. VoiceOver keeps the name.
- **Vitamin D given**: the button fades, its sun becomes a check mark, and it can't be tapped. No corner badge.
- **Off kinds** leave the tray. The rest get equal slots of at most 96 pt, centred: four fill an iPhone 17, two or three stay together. A running sleep or feed keeps its button. Room always stays.
- **Room** lights up in `sleepCard` with a `sleep` outline. The dot on its corner is for trouble only, and the tray has no other: `warning` while reconnecting, `danger` when the room can't be heard. Working well has no dot.
- **Labels** are always there, and stop growing at `xxLarge` text like a tab bar's.
- **The search** for the other iPhone, and with it iOS's local network question, starts with "Listen to Freja", never by opening Room.

### Baby monitor (SWF-176)
- **Words**: two iPhones, a room and sounds. The copy never says station, trigger, sensitivity, nursery or streams (`LocalizationTests`); those are the code's words.
- **The strip** sits between the header and the Sleep card in every state, for as long as this iPhone has a role or a stopped session to explain, and scrolls with the page. Text and color change together: grey when quiet, green with sound, grey with an amber icon while reconnecting, red whenever the room can't be heard, which is exactly when Room's dot is red.
- **Night mode**: sound has an amber outline; the red states are filled amber with black text.
- **One wording** (`TodayFormat.monitorStatus`) for the strip, the row in Room and the sleep drawer, and VoiceOver on Room. Notifications use its titles, with the baby's name.
- **Reacts to**: Loud sounds, Normal, Small sounds. The bars' line shows where that is; it is "the line", as everything is amber in night mode.

### Settings (SWF-183)
- **An option shows only when it does something**: a reminder's time while the reminder is on, Nap times while Sleep is tracked, the feed types while Feed is. Hidden choices are remembered.
- **Reminders are the exception**: one that can't work keeps its row with the switch disabled and one line saying what to turn on, so it doesn't look removed.
- **Feed types** (SWF-220): Breastfeeding, Bottle and Solids choose what this iPhone's Feed sheet offers, and nothing else: what is logged stays on Today. The last one on is disabled and says "At least one stays on". In Swedish the row above them is "Matning", as Solids is "Mat".
- **Rows have no icons**, and every switch is sage. The only color is the circle on a baby's row.
- **Explanations** sit on the row they explain, not in a paragraph under the section.
- **iCloud sync** says "Up to date" only when iCloud was reached and nothing waits to be sent. A problem is written out under the name.
- **Night mode's example** is a made-up Sleep card, always the same, and without an arrow since it opens nothing.

## 4. Screen and navigation map

There is no tab bar. Today is the hub: one `NavigationStack` with a hidden nav bar (`Screens/TodayView.swift`). `RootView` switches on `session.screen`.
```
Launch spinner → [no name] NameView (name + language) → [no household] SetupView: join or start?
    ├─ Start a new household → AddBabyView (name, birth date, due date) → Today
    └─ Join a household → JoinHouseholdView (open the link again, paste it, how to get one) → JoiningView → Today
       A tapped invite goes straight to JoiningView. A failure returns to JoinHouseholdView with the reason and Try again
[household without babies] AddBabyView, with "Join a household instead" when it is your own
StorageRecoveryView replaces the app if the store fails to open (Retry only)
Today (scroll; QuickActionBar, the tray with Room in it, docked at the bottom)
├─ Header: baby name (Menu to switch babies when there are 2+), age (push: Development); glass buttons:
│   ├─ Trends (chart icon) ───────────── push: Trends [Sleep | Breastfeeding | Weight segmented], opens on Sleep
│   │                                         ├─ each page: its sentence, one range 7/14/30/90 days (not Weight), chart, tiles or list
│   │                                         ├─ + (Weight page) → sheet LogWeightView
│   │                                         └─ tap a weight → sheet EditWeightView
│   └─ Settings (sliders icon) ───────── push: Settings
│        ├─ each baby → its page (name, dates, color, Night, Remove) · Add baby
│        ├─ Caregivers → who logs, Invite or Manage sharing (system CKShare sheet), other households on this iPhone (a tap switches Today), Join a household, iCloud sync, Delete or Leave household (alerts)
│        ├─ What we track (with this iPhone's feed types) · Your name and language
│        ├─ Reminders on this iPhone (nap, bedtime, vitamin D)
│        └─ Display: Night mode (Off, Always on, At night with hours) · Time zone (Stockholm, Same as iPhone)
├─ MonitorBanner (the strip, only while monitoring) ─ sheet: RoomSheet at "Listening to Freja", or BabyStationView on the iPhone in the room
├─ DevelopmentLine (until ✕) ──────────── push: Development, also from the age
│                                         ├─ "Now, week 10": the note, and a leap going on as a full card
│                                         ├─ Coming up: the 4 nearest, then Show all · Earlier: newest first. A leap is one row that opens its card in place
│                                         └─ Add a due date (only without one) → the baby's page
├─ SleepCard ─ tap ────────────────────── sheet (.large): SleepPlanSheet | no prediction: RunningSleepView while asleep, else nothing
│                                         Why these times? → push in the sheet: SleepPlanWhyView
│                                         first day: link → PastSleepView
├─ StatusList (read only)
├─ DaySwitcher ‹ › + TimelineList ─ tap ─ sheet: EditEventSheet (bottle, solids and diaper: Time first); long-press → Delete; running row → drawer
└─ QuickActionBar
    Sleep: one tap starts (or opens the running drawer); long-press: Start now / Started 10m ago / Log past sleep → PastSleepView (Edit sleep's layout, no Delete)
    Feed → FeedSheet, with the types on in What we track (start a side → running session in the same sheet → Log bottle; an amount or a solids size saves)
    Diaper → DiaperView (one tap saves) · Vitamin D: one tap logs
    Feed's bottle and solids, and Diaper, have a Time row (now, or any time back to the birth date) and a Note row; Feed's note also goes with a started side
    Room → RoomSheet: Sounds · Listen to Freja → search → Listening to Freja · Leave this iPhone with Freja → advice and Start listening
        └─ the iPhone in the room → full screen: BabyStationView (always Ultra-Dim). While the monitor runs, one row opens it
```
Only one sheet is open at a time (`TodayView.swift:174-200`). Reminder taps deep-link to Today for that baby; taps anywhere on the Live Activity, and sleep widget taps outside its button, do too, with the running-sleep drawer open while a sleep runs; a baby monitor notification opens "Listening to Freja" in RoomSheet.

## 5. Voice and tone

- Calm, plain and reassuring. Short labels in sentence case. No exclamation marks except `Copied!`, which is unused. No emoji. Never alarmist, even in warnings.
- The user is a parent at night. Reminders suggest, they don't nag ("when it suits you"). Development notes are warm, observational and normalizing, and cite 1177 (the Swedish public health guide) for ranges.
- It says "your partner" in onboarding, but "caregivers" in Settings and sharing.
- Swedish is a full peer of English, not a literal translation. Layouts must fit Swedish at large text sizes (`Legend` wraps for this, `Screens/ChartsViews.swift:511`).
- Examples (en): "Bedtime is usually around %1$@–%2$@. Time to dim the lights." · "%@ daily vitamin D, when it suits you." · "Your name shows next to what you log, so your partner knows who did what." · "Comparing is the least useful thing available." (12-month note)

## 6. Known UX debt (all evidenced)

- **Stale copy**: about 41 non-interpolated catalog keys from the retired server/PWA are not referenced in Swift ("Sign in to BabyTabs", "Rotate code", "BabyTabs runs on your home network…"). This was found by heuristic `rg`, so verify before deleting.
- **No motion language**: there are no animation tokens. The one animation checks Reduce Motion (§2).
- **Leftover iPad config**: the app is iPhone-only, but iPad orientation keys remain in `project.pbxproj`. iPhone landscape is allowed but has not been designed for.

## Related
- `docs/architecture.md` covers the modules and domain rules. `AGENTS.md` covers the test charter and SwiftUI gotchas: `clearRow`, custom symbols, `\.palette`.
- `Mockups/` is a separate Xcode project (`BabyTabsMockups.xcodeproj`), not part of the app build. It holds directions A′, B′, C′ and D for Today, Breastfeed and Charts, plus the "Sleep Refresh" set S, 13 screens that served as the visual contract for the sleep work. `Mockups/scripts/capture.sh` regenerates the PNGs.
