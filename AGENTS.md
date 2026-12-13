# Agent notes

## Public repository hygiene

This repository may be public. Anything committed — code, tests, fixtures, docs, screenshots,
commit metadata, PR titles and bodies — can be read by anyone and stays in git history after it
is deleted. Before every commit and PR, check that none of the following is in it:

- **Secrets:** API keys, tokens, passwords, connection strings, private keys, `.env` files. Read
  them from environment variables or user secrets; a committed template is `.env.example` with
  placeholder values only.
- **Apple signing:** Team IDs (`DEVELOPMENT_TEAM` stays `""` in every Xcode target — set your team
  locally and don't commit it; a `Local.xcconfig` override is gitignored), certificates and keys
  (`*.p12`, `*.p8`, `*.cer`), provisioning profiles (`*.mobileprovision`), CloudKit, App Store
  Connect or TestFlight credentials.
- **Personal domains and home infrastructure:** the owner's domains, NAS/Traefik/Tailscale
  hostnames, IP addresses or network layout. Use `example.com`, `example.test` or
  `example.internal` in code, tests and docs. Don't copy existing occurrences into new files.
- **Email addresses:** no personal or work addresses in code, tests or docs (use
  `@example.com`); commit as your GitHub `noreply` address.
- **Real family data:** no real baby or family names, birthdates or logged events in fixtures,
  seed data or screenshots — make them up.
- **Backups and exports:** no real SQLite databases (`*.db`, `*.sqlite*` and their `-wal`/`-shm`
  sidecars) or migration export dumps (`babytabs-export*.json`); all are gitignored. Name
  synthetic fixtures something else (`sample-backup.json`) so they can be committed.
- **Internal paths and URLs:** no URLs of internal tools (self-hosted trackers, agent sessions,
  the factory machine) and no machine-specific paths (`/Users/<name>/…`); use repo-relative
  paths.

## iOS tests: charter

PR CI's `ios` job runs out of time when the UI suite grows (it took up to 29m48s of its 30 min
before SWF-62), so each kind of check has one home:

- **Unit tests** (Swift Testing): copy, languages, formatting, rules, what a switch turns on or
  off, edge cases. When the logic sits in a SwiftUI view body, move it into a pure function in
  `Core/` (`TodayFormat`, `TodayRules`, …) with identical output and test that. Foundation-only
  logic and its tests live in `ios/Packages/BabyTabsCore/` (`swift test`, macOS, seconds); what
  needs the app bundle, the String Catalog, SwiftData or CloudKit stays in `ios/BabyTabsTests/`.
- **Smoke UI tests** (`ios/BabyTabsUITests/`, plan `BabyTabsCI`): only what needs the real app:
  navigation and sheet wiring, accessibility identifiers, data surviving a relaunch, layout geometry
  (the timeline-height guard). Budget: **≤ 8 tests and ≤ 10 `launch()` calls in total**, no loop
  around `launch()`, so `rg -c 'launch\(' ios/BabyTabsUITests` is the launch count. Extend an
  existing journey before adding a test; a new launch means merging or removing another. Each step
  asserts with a message naming what broke (`"R3: resume did nothing"`).
- **Screenshot captures** (`ios/BabyTabsScreenshotTests/`, plan `BabyTabsScreenshots`): PR evidence,
  locale and text-size variants. A separate target, so a new capture can't land in CI; never put
  one in `BabyTabsUITests`. Not run in CI; run it locally and export (commands in `README.md`).
- **No negative waits:** never `XCTAssertFalse(x.waitForExistence(timeout:))`, which idles for the
  whole timeout. Wait for a positive settled state, then assert `.exists == false`, or wait on one
  `NSPredicate(format: "exists == false")` expectation.
  `rg 'XCTAssertFalse\([^)]*waitForExistence' ios/BabyTabsUITests` stays empty.

Plan commands (unit, CI, one class, screenshots + export) are in
[`README.md` § iOS app](./README.md#ios-app). Locally run `swift test` in
`ios/Packages/BabyTabsCore`, `BabyTabsUnit`, and the smoke classes a change can reach. A `Core/`
file below that moved to the package (`ios/Packages/BabyTabsCore/Sources/BabyTabsCore/`) keeps its
row; a `BabyTabsCore/Tests/`-only change needs no smoke class:

| Changed file (`ios/BabyTabs/…`) | Smoke UI test classes |
|---|---|
| `Screens/OnboardingViews.swift`, `Core/OnboardingRules.swift`, `Screens/AddBabyView.swift` | `OnboardingAndSessionsUITests`, `SettingsAccountUITests`, `SettingsHouseholdUITests` |
| `Screens/BreastfeedViews.swift`, `Core/Breastfeed*.swift`, `Core/BreastRecommendation.swift` | `OnboardingAndSessionsUITests` |
| `Screens/LogViews.swift` (shares `SavedConfirmationView`, `SheetHeader`, `DiaperGlyph`), `Core/LogModels.swift`, `Core/LogRules.swift` | `QuickLoggingUITests`, `OnboardingAndSessionsUITests`, `SleepPredictionUITests`, `ChartsAndDevelopmentUITests` |
| `Screens/EditEventViews.swift`, `Screens/SegmentEditorView.swift`, `Core/EventEditModel.swift`, `Core/EventEdit.swift` | `QuickLoggingUITests` |
| `Screens/SleepPlanViews.swift`, `Core/SleepPredictionEngine.swift` | `SleepPredictionUITests`, `SettingsHouseholdUITests` |
| `Screens/ChartsViews.swift`, `Core/ChartsModel*.swift`, `Core/*ChartScale.swift`, `Core/WeightRows.swift` | `ChartsAndDevelopmentUITests` |
| `Screens/SettingsViews.swift`, `Screens/RemindersSection.swift`, `Screens/CloudSharingView.swift` | `SettingsAccountUITests`, `SettingsHouseholdUITests`, `ImportBackupUITests` |
| `Screens/SettingsBabyViews.swift` | `SettingsAccountUITests` |
| `Screens/DevelopmentView.swift`, `Core/Development*.swift`, `Core/LeapSchedule.swift` | `ChartsAndDevelopmentUITests`, `SleepPredictionUITests` |
| `Screens/ImportBackupViews.swift`, `Core/BackupImporter.swift`, `Core/BackupDocument.swift` | `ImportBackupUITests`, `OnboardingAndSessionsUITests` |

- No UI test covers `LogWeightView` (in `ChartsViews.swift`), `SegmentEditorView.swift`,
  `CloudSharingView.swift`, the baby picker or the import from onboarding: run the classes in their
  row, and check the screen by hand.
- Run the whole `BabyTabsCI` plan for any change to: `BabyTabsApp.swift`, `Screens/RootView.swift`,
  `Screens/TodayView.swift`, `Screens/TodayComponents.swift`, `Screens/Components.swift`, `Theme/`,
  `Core/AppSession.swift`, `Core/AccountModels.swift`, `Core/Today*.swift`, `Core/SettingsStore.swift`, `Core/LocalStore*.swift`,
  `Core/LocalModels.swift`, `Core/LocalEventPayloads.swift`, `Core/LocalProfileStore.swift`,
  `Core/LocalSeed.swift`, `Core/AppClock.swift`, `Core/AppTimeZone.swift`, `Core/LanguageSetting.swift`,
  `Core/FlowError.swift`, `Core/Cloud*.swift`, `Core/CKSyncEngineTransport.swift`, `Assets.xcassets/`,
  `Localizable.xcstrings`, `ios/UITestSupport/`, `ios/BabyTabs/Info.plist`, `ios/BabyTabs.xcodeproj`, `ios/*.xctestplan`.
- Adding or editing a UI test: run its class and the classes of every screen it touches.
- Not sure which class covers a file: run the whole `BabyTabsCI` plan.

## iOS formatting

Swift under `ios/` is formatted by `swift-format` (bundled with Xcode) with the root
`.swift-format` (defaults plus 4-space indent, 120 columns, unindented `#if` bodies). Before
committing Swift, run `xcrun swift-format format -i -r ios/`. The `ios` CI job runs
`xcrun swift-format lint --strict -r ios/` first and fails on any finding, before it builds.

## Gotchas

- Screenshotting the frontend with stubbed API responses (Playwright `page.route`): create the context with `serviceWorkers: 'block'` — the app registers its service worker in dev too, and its fetches bypass `page.route`, so the stubs never fire and the app redirects to `/login`.
- iOS simulators are shared with other sessions, which may have one booted: create your own and pass `-destination 'platform=iOS Simulator,id=<UDID>'`, never `name=`.
- iOS (`ios/`): `xcodebuild test` without `-parallel-testing-enabled NO` clones the destination simulator for parallel testing and leaves the original shut down — `xcrun simctl boot <UDID>` again before `simctl install`/`launch`/screenshots.
- iOS store open (`Core/AppBootstrap.swift`): a failed on-disk SwiftData open shows `StorageRecoveryView` and never falls back to an in-memory store (that silently dropped logged events). No smoke test reaches it; after changing it, `StorageOpenError`, `StorageRecoveryView` or `BabyTabsApp.swift`, run `BabyTabsUnit` plus `BabyTabsScreenshotTests/StorageRecoveryScreenshots`, which forces it with the Debug-only `-babytabs-simulate-store-error` (fails the first open; add `always` to fail every retry).
- iOS (`ios/`): `BabyTabsUITests` run locally with zero Docker/backend using Debug launch arguments `-babytabs-reset-store`, `-babytabs-seed-sample`, and `-babytabs-seed-empty-baby` (see `ios/BabyTabs/Core/LocalSeed.swift` and `ios/UITestSupport/UITestSupport.swift`).
- iOS String Catalog: give every key an explicit `en` unit, or no `en.lproj` is built and English lookups can fall back to another table.
- iOS XCUITest: pin the UI language per launch with `app.launchArguments += ["-babytabs-locale", "en"]` (UserDefaults argument domain); omit it on relaunch when verifying persisted language changes.
- `docker compose -p <name> run -d …` containers survive `docker compose -p <name> down`; remove them with `docker rm -f <id>` first.
- Factory GitHub token: `gh pr checks`, `gh run rerun`, check-runs and statuses return 403; read CI through the Actions API instead: `gh api repos/<owner>/<repo>/actions/runs?head_sha=<sha>`, `…/actions/runs/<id>/jobs`, `…/actions/jobs/<id>/logs` (add `--allow-escape-sequences`), and `gh run download <id> -n ios-tests.xcresult` for the failing iOS bundle (`tests.xcresult`, from whichever plan ran).
- The dev backend serves the PWA from `backend/BabyTabs.Api/wwwroot` only if it existed when the backend started: run `npm run build` in `frontend/` first, or restart the backend container after building (`GET /` answers 500 otherwise).
- iOS SwiftUI accessibility: a `GridRow`'s modifiers land on every cell, and an `accessibilityIdentifier` on a container overrides its children's unless it is `.accessibilityElement(children: .contain)`; check identifiers in the XCUITest hierarchy dump.
- iOS UI tests launch with `-babytabs-ui-test` (Debug only: no animations, no 1 Hz re-render of elapsed times, so the app goes idle) and `-babytabs-saved-delay 0.05` (the Saved confirmation returns to Today after 1 s otherwise); a test can pass a longer delay in `extraArguments` to read the confirmation.
- iOS UI test screenshots (`shot()`) are skipped when `TEST_RUNNER_BABYTABS_SKIP_SCREENSHOTS=1`, as in CI; run locally without it to export them as evidence.
- iOS `xcodebuild -only-testing` for a Swift Testing test needs the trailing `()` (`BabyTabsTests/StorePerformanceTests/syncUpload()`); without it 0 tests run and the command still succeeds. `-only-testing` doesn't prune `build-for-testing` either.
- iOS CI picks its simulator with `ios/scripts/ci-resolve-simulator.sh` (newest iOS runtime the selected Xcode's SDK can run, `iPhone 17`) and its Xcode from the `ios` job's `XCODE_VERSION` (runner default with a warning when missing); run the resolver locally to see its pick, and pin with `IOS_SIMULATOR_RUNTIME` / `IOS_SIMULATOR_DEVICE`, which fail when they match nothing.
- `shellcheck` and `actionlint` aren't installed on the factory Mac; run them with Docker (`koalaman/shellcheck:stable`, `rhysd/actionlint:latest -no-color`). actionlint flags `runs-on: xcode-27` as an unknown label; ignore that one with `-ignore 'label "xcode-27" is unknown'`.
- iOS CI: keep it to one `xcode-27` job per PR; GitHub's hosted pool abandoned most jobs (not acquired within 15 min) when a PR asked for three at once.
- iOS XCUITest: SwiftUI `List` rows far off screen aren't in the hierarchy (not even `exists`); call `scrollTo(_:in:)` from `ios/UITestSupport/UITestSupport.swift` before querying or tapping them.
- iOS XCUITest: log sheets and drawers close by tapping Today above them (`dismissSheet` in `ios/UITestSupport/UITestSupport.swift`); Today's elements stay in the query tree under a sheet.
- iOS SwiftUI `List` rows: a row holding several buttons fires all of them on a tap; give each `.buttonStyle(.borderless)` or its own row.
- iOS SwiftUI: a small tappable view (Button or `onTapGesture`) takes touches ~12 pt beyond its frame, so a tap on a read-only view next to it fires it; give the read-only view `.contentShape(.rect).onTapGesture {}` (Today's `StatusListRow`).
- iOS SwiftUI `List`: a `Label` icon drops the custom symbols (`EventKind.diaper.image`, `EventKind.breastfeed.image`); put the image in an `HStack` with an explicit font.
- iOS custom symbols with weight masters (`breastfeed.symbolset`: Ultralight-S, Regular-S, Black-S): every master needs the same contours and point count in the same order, or Xcode can't interpolate the other weights. Outline strokes so the masters differ only in stroke width, and fill nonzero (overlaps union, holes run the other way).
- iOS SwiftUI `List`: text in a row with a zero leading `listRowInsets` loses the first letter of each line; use `clearRow()` (inset) for text, `clearRow(edgeToEdge: true)` only for buttons and grids.
- iOS CloudKit sync is off in unit tests (XCTest detected) and UI tests (`UITestSupport.launch` adds `-babytabs-disable-sync` unless `sync: true`; then also pass `-babytabs-sync-status noAccount`, since CI simulators may never answer `accountStatus()`); test sync logic with the in-memory server in `ios/BabyTabsTests/CloudSyncTestSupport.swift`, not live iCloud.
- iOS CloudKit invites: `CloudSyncManager.inviteShare(title:)` runs against an injected `CloudShareDatabase`; test it with `StubShareDatabase` (`ios/BabyTabsTests/CloudInviteTests.swift`), since `shareForInvite` needs a real `CKContainer`. `cloudkit.share` is declared in `ios/cloudkit-schema.ckdb` next to `Users` and must stay there: `cktool import-schema` replaces the whole Development schema, so removing a CloudKit-managed type fails every import ("invalid attempt to delete cloudkit managed record type").
- iOS String Catalog edits by script: `json.dumps(data, ensure_ascii=False, indent=2)` with keys sorted reproduces Xcode's formatting byte-for-byte; other separators rewrite the whole file.
- iOS backup import: `ios/BabyTabsTests/Fixtures/sample-backup.json` is generated by `scripts/test_export_nas_sqlite.py` (which fails when it drifts); after changing the script or its sample DB, regenerate with `BABYTABS_UPDATE_FIXTURE=1 python3 -m unittest scripts/test_export_nas_sqlite.py`. UI tests feed it through the Debug-only `-babytabs-import-file <path>`, since XCUITest can't drive the system file picker.
- SQLite: a `.backup` copy of a WAL-mode database can't be opened with `mode=ro` when it has no `-wal` sidecar ("unable to open database file"); `scripts/export-nas-sqlite.py` falls back to `immutable=1` only in that case.
- iOS Today's Sleep card bubble shows only while the track is held, and `press(forDuration:)` lets go before a screenshot: capture it with the Debug-only `-babytabs-preview-track-section done|wait|window` (`BabyTabsScreenshotTests/SleepCardScreenshots`).
- iOS SwiftUI: a UI test stuck at `App event loop idle notification not received` / `Timed out while evaluating UI query` with the app at 100 % CPU is a layout loop; check `onGeometryChange` sizes that feed views able to grow the measured view (draw those in an `.overlay`).
- iOS Today and its two sleep sheets read colors from the `\.palette` environment (Ultra-Dim Night Mode, SWF-68), not `Theme.Colors`; a view added there must too, or it stays bright at night. Force the mode in captures with `-babytabs-night-mode YES`.
- iOS time-of-day UI tests and screenshots: start the app clock with `-babytabs-now <ISO8601>` (Debug only, `AppClock`) and seed with `-babytabs-seed-sleep-history <awake|asleep|pastWindow|evening|nightWaking|twoBabies|pattern>` (`pattern`: five weeks with split nights and an unlogged day, for the Sleep charts); Charts reads the same clock; the simulator status bar still shows the real time.
- iOS UI tests: don't assert on elapsed text (`N min ago`) after a real-clock start; CI runs journeys ~1.6× slower and the minute moves. Assert on clock times (`sleepStartedAt`) or pin `-babytabs-now`.
- iOS UI test screenshots of a running timer with minutes on it: launch with `-babytabs-now` set N minutes in the past, start or switch, then relaunch (`.keepStore`) without it; the clock offset is read once per launch (`BreastfeedDrawerScreenshots.testBreastfeedDrawerScreenshots`).
- iOS Debug `UserDefaults` launch arguments are parsed as property lists: `-key NO` arrives as the string `"NO"`, which `defaults.bool(forKey:)` reads as false but `object(forKey:) as? Bool` ignores; pass `-babytabs-nap-prediction "<false/>"` for keys read with `as? Bool`.
- iOS notification screenshots (`BabyTabsScreenshotTests/ReminderScreenshots`): the simulator's Notification Center doesn't open a long-pressed notification, so the capture pulls down the live banner (one `-babytabs-reminder-demo nap|vitamind` per launch, fired 12 s out) and taps *Allow* on springboard's permission alert; UI tests skip that alert with `-babytabs-fake-notification-auth granted|denied`.
- iOS `xcodebuild test -resultBundlePath <path>`: the path must not exist yet, or `xcodebuild` exits 64 without running a test; `rm -rf` it first.
- iOS simulators: when `simctl create <name> "iPhone 17"` fails on the default runtime, name it: `xcrun simctl create <name> "iPhone 17" com.apple.CoreSimulator.SimRuntime.iOS-27-2`.
- iOS CI: `Failed to get background assertion for target app with pid <n>` or `Application '…' does not have a process ID` at `UITestSupport.swift` `app.launch()` (or `Failed to terminate com.narvallabs.babytabs:0`) is the runner's simulator failing to launch or terminate the app, not a test bug: the simulator log shows the app exiting on time while `runningboardd` lags. The `Run tests` step retries a failed test once (`-retry-tests-on-failure -test-iterations 2`); a test that fails both times is real.
- iOS CI: a UI test killed by the job timeout (`Test crashed with signal term`) leaves a 0 s screen recording; the last `Check for interrupting elements` line in the job log is where it hung.
- iOS `xcodebuild test` passes an environment variable to the tests only with the `TEST_RUNNER_` prefix (`TEST_RUNNER_BABYTABS_SKIP_SCREENSHOTS` arrives as `BABYTABS_SKIP_SCREENSHOTS`); `swift test` passes the shell's as is (`BABYTABS_BACKTEST_JSON`).
- iOS time zone: never build `TimeZone(identifier:)` or read `TimeZone.current` for app days and clock times; use `AppTimeZone.current` (Stockholm, or the device zone when *Follow device timezone* is on) or take an `in zone:` parameter, as the engine, `NightSleepRule`, `SleepPatternStats` and `ReminderPlanner` do. The switch lives in the simulator's `UserDefaults` and survives launches, so `UITestSupport.launch` pins it off (`followsDeviceTimeZone: false`); pass `nil` to read the stored value after a relaunch.
- iOS manual device-zone runs: a test plan's `TZ` doesn't reach a `simctl launch`ed app; use `SIMCTL_CHILD_TZ=America/New_York xcrun simctl launch <UDID> com.narvallabs.babytabs -babytabs-follow-device-timezone YES`. UI tests disable the 1 Hz loop (`-babytabs-ui-test`), so the live prediction re-run (`TodayStore.recomputePredictionIfDue`) is only visible in a manual launch.
- iOS SwiftData (main actor): fetch `StoredEvent` with a `#Predicate` (and `fetchLimit`/`sortBy` for one row), never a bare `FetchDescriptor` filtered in Swift; a sync batch reads its events once through `CloudRecordMapper.EventLookup`, since a fetch per record also matches the batch's unsaved changes (O(changed rows) each). `StorePerformanceTests` guards both on an import-sized store.
