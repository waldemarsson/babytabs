# BabyTabs

PWA for tracking baby sleep, feeding, diapers, weight, and a daily vitamin D dose, with charts for
weight, breastfeeding, and sleep. The SvelteKit static frontend and .NET backend run in one container,
with SQLite persisted on NAS-local storage.

See [`docs/mvp.md`](./docs/mvp.md) for product scope, [`docs/active-roadmap.md`](./docs/active-roadmap.md)
for deferred work, and [`docs/architecture.md`](./docs/architecture.md) for the runtime/deploy design.
The native iOS client is planned in [`docs/ios-roadmap.md`](./docs/ios-roadmap.md).

## Repo layout

```
backend/    .NET app (SPA host + /api/*)
frontend/   SvelteKit app (adapter-static)
ios/        Native iOS app (Xcode project, SwiftUI)
docker/     Single-container Dockerfile
.github/workflows/  CI (ci.yml) + releases (release.yml)
docs/       Product spec, architecture, roadmap
```

## Run locally

```
npm --prefix frontend install
npm --prefix frontend run build   # emits static SPA into backend/BabyTabs.Api/wwwroot
docker compose up
curl localhost:8080/api/health    # 200
```

`docker-compose.yml` runs the backend (`dotnet run` via the .NET SDK image, source bind-mounted
from `backend/`), using SQLite persistence at `/data/babytabs.db` via a named Docker volume. It
serves whatever's already built into `wwwroot` — rebuild the frontend after SPA changes. This is
a dev-only setup; the production single-container image is `docker/Dockerfile` (see T6).

## iOS app

The pure domain logic (models, rules, chart scales, leap and development schedules, the sleep
prediction engine) is the local Swift package `ios/Packages/BabyTabsCore/`; SwiftData, CloudKit,
the String Catalog formatters and the screens stay in the app. Its tests run on macOS in seconds,
with no simulator; CI runs them first:

```
cd ios/Packages/BabyTabsCore && swift test   # CI: TZ=Pacific/Auckland, which the zone check needs
```

Three test plans (`ios/*.xctestplan`), picked with `-testPlan`:

```
# BabyTabsCI (the scheme's default, what PR CI runs): unit tests + the smoke UI suite
xcodebuild test -project ios/BabyTabs.xcodeproj -scheme BabyTabs -testPlan BabyTabsCI \
  -destination 'platform=iOS Simulator,name=iPhone 17' -parallel-testing-enabled NO

# BabyTabsUnit: unit tests only
xcodebuild test -project ios/BabyTabs.xcodeproj -scheme BabyTabs -testPlan BabyTabsUnit \
  -destination 'platform=iOS Simulator,name=iPhone 17' -parallel-testing-enabled NO

# One smoke UI test class
xcodebuild test -project ios/BabyTabs.xcodeproj -scheme BabyTabs \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -only-testing:BabyTabsUITests/QuickLoggingUITests -parallel-testing-enabled NO

# BabyTabsScreenshots: PR screenshots (not run in CI), then export them as PNGs
xcodebuild test -project ios/BabyTabs.xcodeproj -scheme BabyTabs -testPlan BabyTabsScreenshots \
  -destination 'platform=iOS Simulator,name=iPhone 17' -parallel-testing-enabled NO \
  -resultBundlePath /tmp/screens.xcresult
xcrun xcresulttool export attachments --path /tmp/screens.xcresult --output-path /tmp/screens
```

The UI tests (`ios/BabyTabsUITests/`, `ios/BabyTabsScreenshotTests/`, sharing
`ios/UITestSupport/`) run against the app's local store and need no backend.
`-parallel-testing-enabled NO` runs them serially on the destination simulator, as CI does; with
parallel clones a UI test's app launch can time out. When several simulators share a name, use
`id=<UDID>` (from `xcrun simctl list devices`) instead of `name=…`. Every plan sets
`TZ=Pacific/Auckland`, so a test that reads the device zone instead of `AppTimeZone.current`
(`Europe/Stockholm` unless *Follow device timezone* is on) fails.
Run the screenshot plan without `TEST_RUNNER_BABYTABS_SKIP_SCREENSHOTS=1` in the shell, or it
captures nothing. CI's `ios` job runs `BabyTabsUnit` when a pull request touches `ios/` or
`ci.yml`, and `BabyTabsCI` when it touches files the smoke UI tests can see (gates in
`.github/workflows/ci.yml`).

iCloud sync and caregiver sharing (CloudKit), the owner's one-time signing and schema deploy, and
the TestFlight QA checklist, and the one-time cutover of the NAS history (`scripts/export-nas-sqlite.py` → *Import backup*) are in [`docs/cloudkit-setup.md`](./docs/cloudkit-setup.md). Tests and
simulators run unsigned with sync off (`-babytabs-disable-sync`).

Today's nap prediction is computed on the device from the last 60 days of sleep logs
(`ios/Packages/BabyTabsCore/Sources/BabyTabsCore/SleepPredictionEngine.swift`; the model and its
sources are in its doc comments). Whether a sleep counts as night or a nap is decided in one place,
`NightSleepRule.swift`, which the engine, Today's totals and the sleep confirmations share. A parent's nap count and target bedtime from the Sleep plan sheet (SWF-72) are kept per baby on that iPhone only (`UserDefaults`, never synced), so two caregivers' phones can plan differently; Today, the sheet and the nap/bedtime reminders all use it. To measure its accuracy on real history without committing it, point the opt-in
backtest at a backup — the NAS JSON export or a read-only copy of the SQLite database — and run
only that suite; it prints walk-forward nap-start error per baby next to two simple baselines:

```
cd ios/Packages/BabyTabsCore
BABYTABS_BACKTEST_JSON=/path/to/export.json swift test --filter SleepPredictionBacktestTests
# or BABYTABS_BACKTEST_SQLITE=…
```

`ios/scripts/seed-today.sh` seeds a household with two caregivers and a busy yesterday and today,
for comparing the app's Today with the PWA's on the same data. `ios/scripts/seed-charts.sh` does the same for
Charts (weights and 30 days of sleeps and breastfeeds).

## Deploy

Merging to `main` does not build anything; `ci.yml` runs on pull requests only. To publish a
release, tag a commit on `main` and push the tag:

```bash
git tag v0.0.1      # v<version> or v<version>-<suffix>
git push origin v0.0.1
```

`<version>` must match `version` in `frontend/package.json` (bump it there for a new version), or
the workflow fails before building. `.github/workflows/release.yml` then builds the single
`linux/amd64` image from `docker/Dockerfile`, publishes it to `ghcr.io/waldemarsson/babytabs` as
`:<tag>`, `:<full-commit-sha>` and `:latest`, and creates a GitHub release named after the tag.
NAS deployment configuration is outside this repository; it must pull the image and mount
persistent local storage at `/data`.

The workflow uses the repository `GITHUB_TOKEN`; no repository variables or external registry
credentials are required. Before anonymous NAS pulls work, an administrator must set the GHCR
package visibility to **Public** in GitHub's package settings.

Full design: [`docs/architecture.md`](./docs/architecture.md).

## API contract

[`docs/openapi.json`](./docs/openapi.json) is the API's OpenAPI document, committed as the contract
native clients are written against. `OpenApiEndpointTests` fails when it no longer matches what the
API serves; after an intended API change, regenerate it and commit the diff:

```bash
cd backend && BABYTABS_UPDATE_OPENAPI=1 dotnet test BabyTabs.Api.IntegrationTests --filter FullyQualifiedName~OpenApiEndpointTests
```

Outside Production the running API also serves it at `/openapi/v1.json`, browsable with Scalar at
`/scalar/v1`.
