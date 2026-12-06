# BabyTabs design mockups

Three iOS-native dark-theme directions for BabyTabs, each built in SwiftUI on the same three
screens (Today, a running Breastfeed, Charts), so you can compare them side by side and pick one.
It's an exploration. The mockups use static sample data (one baby, two caregivers, a Saturday
frozen at 14:30) and never call the API.

| Direction | Idiom | Charts reached by | Logging reached by |
|---|---|---|---|
| A · System | Apple Health / Settings: inset grouped lists, large titles | Liquid Glass tab bar | `+` menu → sheets with detents |
| B · Glass | Liquid Glass widgets, Live Activity-style hero | Glass button on Today (push) | Floating glass quick-log bar |
| C · Journal | Fitness / Journal: rings, the timeline as the main content | Day / Trends switch in the nav bar | Persistent Maps-style bottom sheet |

The mockups live in their own Xcode project (`BabyTabsMockups.xcodeproj`, bundle id
`com.narvallabs.babytabs.mockups`). `ios/BabyTabs.xcodeproj`, its scheme, its tests and CI's `ios`
job don't see them.

## Regenerate the images

Needs Xcode 27 with an iOS 27 runtime and an `iPhone 17` device type. Each script creates its own
simulator and deletes it on exit.

```bash
# The nine mockups and the 3×3 comparison sheet: A-today.png … C-charts.png, comparison.png
ios/Mockups/scripts/capture.sh <output-dir>

# The current app on the same screens, from seeded data: current-*.png and baseline.png
BABYTABS_PORT=8191 docker compose -p mockups up -d
BABYTABS_PORT=8191 COMPOSE_PROJECT_NAME=mockups ios/Mockups/scripts/capture-baseline.sh <output-dir>
```

`capture-baseline.sh` seeds fresh accounts with `ios/scripts/seed-today.sh` and `seed-charts.sh`.
It then copies `baseline/BaselineCaptureTests.swift` into `ios/BabyTabsUITests` for that one run
and removes it on exit. The same limits as the e2e tests apply: run it from 04:00 Stockholm time,
and at least a minute after any other sign-in run.

To browse the mockups by hand, run the `BabyTabsMockups` scheme. Without launch arguments, it
opens a list of all nine. `-direction A|B|C -screen today|breastfeed|charts` opens one of them.
