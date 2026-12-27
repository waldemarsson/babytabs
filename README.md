# BabyTabs

Native iOS app for tracking baby sleep, feeding, diapers, weight, and a daily vitamin D dose, with
charts for weight, breastfeeding, and sleep, on-device nap prediction, developmental notes and leap
tracking, local reminders, a sleep sound player, and a sleep Live Activity widget.

Everything lives on-device in SwiftData and syncs between caregivers through CloudKit
(`CKSyncEngine` + zone-wide `CKShare`). There is no BabyTabs server.

See [`docs/architecture.md`](./docs/architecture.md) for the module layout and domain invariants,
and [`docs/cloudkit-setup.md`](./docs/cloudkit-setup.md) for CloudKit schema deployment, signing,
Xcode Cloud / TestFlight setup, and backup import.

## Repo layout

```
ios/                Native iOS app, Swift package, tests, widget extension, and mockups
  BabyTabs/         SwiftUI app target (`com.narvallabs.babytabs`)
  BabyTabsWidgets/  Live Activity widget extension (`com.narvallabs.babytabs.widgets`)
  LiveActivityShared/ Shared Live Activity attributes, App Group constant, and stop intent
  Packages/BabyTabsCore/ Foundation-only Swift package (domain rules, models, sleep engine)
  BabyTabsTests/    Unit tests (SwiftData, CloudKit, String Catalog, theme)
  BabyTabsUITests/  UI smoke (`BabyTabsCI` plan) and UI journeys (`BabyTabsFull` plan)
  BabyTabsScreenshotTests/ Screenshot capture target (`BabyTabsScreenshots` plan)
  UITestSupport/    Shared launch and seed helpers for UI and screenshot tests
  ci_scripts/       Xcode Cloud post-clone signing hook (`ci_post_clone.sh`)
  scripts/          CI build, simulator resolver and test scripts
  Mockups/          Standalone SwiftUI mockup project (`BabyTabsMockups.xcodeproj`)
  cloudkit-schema.ckdb CloudKit schema definition for `cktool`
docs/               Architecture and CloudKit / TestFlight setup docs
scripts/            Rerun of CI jobs that never got a macOS runner
.github/workflows/  PR CI (`ci.yml`), UI journeys on `main` (`ios-full.yml`), automatic reruns (`rerun-macos-jobs.yml`)
```

## iOS app

The app runs on iOS 18 and later; its widgets and Live Activities need iOS 27.

The pure domain logic (models, rules, chart scales, leap and development schedules, the sleep
prediction engine) is the local Swift package `ios/Packages/BabyTabsCore/`; SwiftData, CloudKit,
the String Catalog formatters, and the screens stay in the app. Its tests run on macOS in seconds,
with no simulator; CI runs them first:

```bash
cd ios/Packages/BabyTabsCore && TZ=Pacific/Auckland swift test
```

Format and lint Swift under `ios/` with `.swift-format`:

```bash
xcrun swift-format format -i -r ios/
xcrun swift-format lint --strict -r ios/
```

Four test plans (`ios/*.xctestplan`), picked with `-testPlan`:

```bash
# BabyTabsCI (the scheme's default, what PR CI runs): unit tests + the UI smoke
xcodebuild test -project ios/BabyTabs.xcodeproj -scheme BabyTabs -testPlan BabyTabsCI \
  -destination 'platform=iOS Simulator,id=<UDID>' -parallel-testing-enabled NO

# BabyTabsFull: the UI journeys (CI runs them on main, after merge)
xcodebuild test -project ios/BabyTabs.xcodeproj -scheme BabyTabs -testPlan BabyTabsFull \
  -destination 'platform=iOS Simulator,id=<UDID>' -parallel-testing-enabled NO

# BabyTabsUnit: unit tests only
xcodebuild test -project ios/BabyTabs.xcodeproj -scheme BabyTabs -testPlan BabyTabsUnit \
  -destination 'platform=iOS Simulator,id=<UDID>' -parallel-testing-enabled NO

# One UI journey
xcodebuild test -project ios/BabyTabs.xcodeproj -scheme BabyTabs -testPlan BabyTabsFull \
  -destination 'platform=iOS Simulator,id=<UDID>' \
  -only-testing:BabyTabsUITests/QuickLoggingUITests -parallel-testing-enabled NO

# BabyTabsScreenshots: PR screenshots (not run in CI), then export them as PNGs
xcodebuild test -project ios/BabyTabs.xcodeproj -scheme BabyTabs -testPlan BabyTabsScreenshots \
  -destination 'platform=iOS Simulator,id=<UDID>' -parallel-testing-enabled NO \
  -resultBundlePath /tmp/screens.xcresult
xcrun xcresulttool export attachments --path /tmp/screens.xcresult --output-path /tmp/screens
```

The UI tests (`ios/BabyTabsUITests/`, `ios/BabyTabsScreenshotTests/`, sharing
`ios/UITestSupport/`) run against the app's local store with sync disabled (`-babytabs-disable-sync`).
`-parallel-testing-enabled NO` runs them serially on the destination simulator, as CI does; with
parallel clones a UI test's app launch can time out. Resolve `<UDID>` with `xcrun simctl list devices`
rather than passing `name=…` when multiple simulators share a name. Every plan sets
`TZ=Pacific/Auckland`, so a test that reads the device zone instead of `AppTimeZone.current`
(`Europe/Stockholm` unless *Time zone: Same as iPhone* is on) fails. Run the screenshot plan without
`TEST_RUNNER_BABYTABS_SKIP_SCREENSHOTS=1` in the shell, or it captures nothing.

CI tests in two tiers:

- **Pull requests to `main`** (`.github/workflows/ci.yml`): `swift-format lint --strict`,
  `BabyTabsCore` tests, then `BabyTabsCI` (unit tests and a UI smoke of at most 3 tests and 4 app
  launches), or `BabyTabsUnit` when the diff can't affect the UI. A PR without iOS changes, or that
  only changes Markdown, starts no macOS job.
- **`main`** (`.github/workflows/ios-full.yml`): the 8 UI journeys (`BabyTabsFull`), on every push that
  can affect the UI. Run them on any branch with `gh workflow run ios-full.yml --ref <branch>`.

GitHub sometimes has no macOS runner and cancels the job after about 15 minutes.
`.github/workflows/rerun-macos-jobs.yml` starts when a CI run ends red and reruns such jobs, at most
five times per run. Turn it off with `gh workflow disable rerun-macos-jobs.yml`, on again with
`gh workflow enable rerun-macos-jobs.yml`; a wait in progress notices within 5 minutes and never reruns
after that. `gh workflow run rerun-macos-jobs.yml` starts it by hand. The rules are in
[`docs/architecture.md`](./docs/architecture.md#5-ci-and-release).

iCloud sync and caregiver sharing (CloudKit), one-time signing and schema deployment, Xcode Cloud
TestFlight releases, the two-iPhone QA checklist, and JSON backup import are documented in
[`docs/cloudkit-setup.md`](./docs/cloudkit-setup.md).

## Sleep prediction backtest

Today's nap prediction is computed on the device from the last 60 days of sleep logs
(`ios/Packages/BabyTabsCore/Sources/BabyTabsCore/SleepPredictionEngine.swift`; the model and its
sources are in its doc comments). Whether a sleep counts as night or a nap is decided in one place,
`NightSleepRule.swift`, which the engine, Today's totals, and the sleep confirmations share. A
parent's nap count and target bedtime from the Sleep plan sheet are kept per baby on that iPhone
only (`UserDefaults`, never synced), so two caregivers' phones can plan differently; Today, the
sheet, and the nap/bedtime reminders all use it.

To measure prediction accuracy on real history without committing it, point the opt-in backtest at a
local backup (JSON export or a read-only SQLite copy) and run only that suite; it prints
walk-forward nap-start error per baby next to two simple baselines:

```bash
cd ios/Packages/BabyTabsCore
BABYTABS_BACKTEST_JSON=/path/to/export.json swift test --filter SleepPredictionBacktestTests
# or BABYTABS_BACKTEST_SQLITE=/path/to/copy.db
```

Local database copies (`*.db`, `*.sqlite*`) and migration exports (`babytabs-export*.json`) are
gitignored.

## Release

TestFlight builds are archived and distributed by Xcode Cloud (see
[`docs/cloudkit-setup.md`](./docs/cloudkit-setup.md#xcode-cloud-testflight-builds)). Bump
`MARKETING_VERSION` in `ios/BabyTabs.xcodeproj` for a new visible version; Xcode Cloud supplies
`CI_BUILD_NUMBER`.
