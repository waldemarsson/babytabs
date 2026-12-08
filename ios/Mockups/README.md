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
