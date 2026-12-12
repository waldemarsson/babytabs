# BabyTabs design mockups

Four iOS-native dark-theme directions for BabyTabs, each built in SwiftUI on the same three
screens (Today, a running Breastfeed, Charts), so you can compare them side by side and pick one.
It's an exploration. The mockups use static sample data (one baby, two caregivers, a Saturday
frozen at 14:30) and never call the API.

All four put density first. Today's first screen shows at least what the current app shows,
without scrolling: the status of all four tracked kinds, the day summary, the development note
and the timeline (all 8 sample rows). The directions differ in iOS idiom and navigation:

| Direction | Idiom | Charts reached by | Logging reached by |
|---|---|---|---|
| A′ · System, compact | Health / Settings: compact inset grouped list, inline title | Liquid Glass tab bar | `+` toolbar menu → sheets |
| B′ · Current, made native | Today's cards and sage/peach palette, SF Pro and system controls | Glass button in Today's header (push) | The status tiles (one tap), as today |
| C′ · Timeline-first | Status strip above a timeline, system category colors | Day / Trends switch in the nav bar | Bottom toolbar, one button per kind |
| D · B′ × C′ | B′'s header, development card and two-line status cards; C′'s timeline and toned-down category colors | Trends icon in Today's header (push) | Glass quick-action bar at the bottom; a running feed opens in a drawer |

The mockups live in their own Xcode project (`BabyTabsMockups.xcodeproj`, bundle id
`com.narvallabs.babytabs.mockups`). `ios/BabyTabs.xcodeproj`, its scheme, its tests and CI's `ios`
job don't see them.

## Regenerate the images

Needs Xcode 27 with an iOS 27 runtime and an `iPhone 17` device type. Each script creates its own
simulator and deletes it on exit.

```bash
# The twelve mockups and the 4×3 comparison sheet: A-today.png … D-charts.png, comparison.png
ios/Mockups/scripts/capture.sh <output-dir>

# The current app on the same screens, from seeded data: current-*.png and baseline.png
BABYTABS_PORT=8191 docker compose -p mockups up -d
BABYTABS_PORT=8191 COMPOSE_PROJECT_NAME=mockups ios/Mockups/scripts/capture-baseline.sh <output-dir>
```

`capture-baseline.sh` seeds fresh accounts with `ios/scripts/seed-today.sh` and `seed-charts.sh`.
It then copies `baseline/BaselineCaptureTests.swift` into `ios/BabyTabsUITests` for that one run
and removes it on exit. The same limits as the e2e tests apply: run it from 04:00 Stockholm time,
and at least a minute after any other sign-in run.

`capture-screens.sh` shoots the screens outside Today, the log sheets and Charts (Settings, the
edit sheet, Development, Log weight, sign-in and onboarding) as `<prefix>-<state>-<language>.png`,
for before/after comparisons. It seeds its own accounts; run it on each commit to compare:

```bash
BABYTABS_PORT=8191 COMPOSE_PROJECT_NAME=mockups ios/Mockups/scripts/capture-screens.sh <output-dir> after en,sv
```

To browse the mockups by hand, run the `BabyTabsMockups` scheme. Without launch arguments, it
opens a list of them all. `-direction A|B|C|D -screen today|breastfeed|charts` opens one of them.

## Sleep Refresh (SWF-76)

A fifth set, direction `S`: the target state of the sleep work in SWF-68–75, drawn on the shipping
app's look (`ios/BabyTabs/Theme/Theme.swift` and the current Today components, copied into the
mockup target rather than referenced). The owner approves it once; the build issues use the
captures as their visual contract. Every screen shows the same synthetic Saturday
(`SleepRefreshData.swift`): Elsa, 9 weeks, night Fri 22:00–06:10, naps 08:15–08:45 and
12:10–12:40, awake since 12:40; the running-nap screens add a nap from 14:12. The charts draw 30
generated days around it, with Nov 29 left empty.

| # | `-screen` | Shows | For |
|---|---|---|---|
| 1 | `today-awake` | Today at 14:30: prediction line with wake-window accent, night vs naps total, calendar jump | SWF-68, SWF-72 |
| 2 | `today-menu` | The Sleep button's long-press menu (drawn static) | SWF-68 |
| 3 | `today-asleep` | A running nap: purple Sleep row with a chevron | SWF-68 |
| 4 | `today-night` | Ultra-Dim Night Mode at 03:00 | SWF-68 |
| 5 | `sleep-running` | Running sleep sheet: −5/−10/−15m, note, Night sleep, White noise (later) | SWF-68, SWF-71 |
| 6 | `sleep-past` | Log past sleep sheet | SWF-68 |
| 7 | `plan-strip` | Sleep plan, option A: 24-hour strip, nap count, target bedtime, leap note | SWF-72 |
| 8 | `plan-ring` | Sleep plan, option B: 24-hour ring | SWF-72 |
| 9 | `plan-whatif` | Compare `Auto (4)` with `3 naps`, and What if she wakes now / +15m / +30m | SWF-72 |
| 10 | `charts-pattern` | 24-hour Sleep Pattern raster (14 days) and the KPI strip | SWF-70 |
| 11 | `charts-totals` | Night vs naps per day, 7-day average, age-typical band | SWF-70 |
| 12 | `settings` | Reminders and Display & time settings | SWF-69, SWF-71, SWF-68 |
| 13 | `lock-reminders` | The three calm notifications with their actions | SWF-69 |
| 14 | `later-live` | Live Activity, Dynamic Island, Watch Smart Stack (preview) | SWF-73 |
| 15 | `later-widgets` | Home Screen, Lock Screen and StandBy widgets (preview) | SWF-75 |
| 16 | `later-noise` | White/Pink/Brown noise player (preview) | SWF-74 |

Add `-lang sv` to `today-awake`, `plan-strip` or `charts-pattern` for the draft Swedish copy (the
final strings belong to the build issues). Open one by hand with
`xcrun simctl launch <udid> com.narvallabs.babytabs.mockups -direction S -screen today-awake`, or
pick it from the list under "S · Sleep Refresh".

```bash
# The 19 captures (S-<screen>.png, S-<screen>-sv.png) and three overview sheets:
# sleep-refresh.png (1–13), sleep-refresh-later.png (14–16), sleep-refresh-sv.png (en next to sv)
ios/Mockups/scripts/capture-sleep.sh <output-dir>
```

System surfaces (notifications, Live Activity, Dynamic Island, Watch, widgets) are SwiftUI views
at their system sizes, not extensions. `sheet.swift --tiles <per-row> <label=file,…>` lays out
the overview sheets; the rows × columns form `capture.sh` uses is unchanged.

## Today sleep (SWF-77)

Direction `T`: the prediction line and the Sleep row at the top of Today, redrawn four ways next to
the shipping layout, in two states: asleep at 21:47 (a bedtime sleep from 21:02, five naps done) and
awake at 16:05 (three naps done). One synthetic day, `TSDay` in `TodaySleep.swift`.

| Variant | `-screen <variant>-asleep\|awake` | Change |
|---|---|---|
| Now | `current` | The shipping layout |
| A · Small | `polish` | Accent becomes the card's flush bottom edge; Sleep row always two lines: total right as Feed, night and naps split by glyph |
| B · Medium | `split` | The prediction card fills as it progresses (with %); the Sleep row adds a night / naps / rest-of-24 h bar and a legend |
| C · Sleep card | `card` | Prediction and Sleep row merge: big elapsed time, a track from the stretch start to the end of the window (window shaded), three stats |
| D · 24 h strip | `strip` | One card with today's 24-hour strip (night, naps, running, predicted dashed, now line) and the same three stats |

```bash
# T-<variant>-<state>.png and today-sleep.png (variants × states); Swedish unless `en` is passed
ios/Mockups/scripts/capture-today-sleep.sh <output-dir> [en|sv]
```
