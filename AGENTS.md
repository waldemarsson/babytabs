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

## iOS tests: what to run locally

Commands (unit only, one UI class, full suite) are in [`README.md` § iOS app](./README.md#ios-app).
CI runs every UI test on pull requests that touch the app, so locally run the unit tests plus the
`BabyTabsUITests` classes a change can reach:

| Changed file (`ios/BabyTabs/…`) | UI test classes |
|---|---|
| `Screens/OnboardingViews.swift`, `Core/OnboardingRules.swift` | `OnboardingUITests`, `ImportBackupUITests` (+ `SettingsAndDevelopmentUITests` for `OnboardingRules`) |
| `Screens/AddBabyView.swift` | `OnboardingUITests`, `SettingsAndDevelopmentUITests`, `ImportBackupUITests` |
| `Screens/BreastfeedViews.swift`, `Core/Breastfeed*.swift`, `Core/BreastRecommendation.swift` | `TrackingUITests` |
| `Screens/LogViews.swift` (shares `SavedConfirmationView`, `SheetHeader`, `DiaperGlyph`), `Core/LogModels.swift` | `TrackingUITests`, `ChartsUITests`, `SleepPredictionUITests` |
| `Screens/EditEventViews.swift`, `Screens/SegmentEditorView.swift`, `Core/EventEditModel.swift` | `TrackingUITests`, `SleepPredictionUITests` |
| `Screens/SleepPlanViews.swift`, `Core/SleepPredictionEngine.swift` | `SleepPredictionUITests` |
| `Screens/ChartsViews.swift`, `Core/ChartsModel*.swift`, `Core/*ChartScale.swift`, `Core/WeightRows.swift` | `ChartsUITests`, `ImportBackupUITests` |
| `Screens/SettingsViews.swift`, `Screens/CloudSharingView.swift` | `SettingsAndDevelopmentUITests`, `ImportBackupUITests` |
| `Screens/SettingsBabyViews.swift`, `Screens/DevelopmentView.swift`, `Core/Development*.swift` | `SettingsAndDevelopmentUITests` |
| `Core/LeapSchedule.swift` | `SettingsAndDevelopmentUITests`, `SleepPredictionUITests`, `ImportBackupUITests` |
| `Screens/ImportBackupViews.swift`, `Core/BackupImporter.swift` | `ImportBackupUITests` |

- No UI test covers `LogWeightView` (in `ChartsViews.swift`), `SegmentEditorView.swift` or
  `CloudSharingView.swift`: run the classes in their row, and check the screen by hand or add a test.
- Run the full `BabyTabsUITests` suite for any change to: `BabyTabsApp.swift`, `Screens/RootView.swift`,
  `Screens/TodayView.swift`, `Screens/TodayComponents.swift`, `Screens/Components.swift`, `Theme/`,
  `Core/AppSession.swift`, `Core/AccountModels.swift`, `Core/Today*.swift`, `Core/SettingsStore.swift`, `Core/LocalStore*.swift`,
  `Core/LocalModels.swift`, `Core/LocalEventPayloads.swift`, `Core/LocalProfileStore.swift`,
  `Core/LocalSeed.swift`, `Core/AppClock.swift`, `Core/AppTimeZone.swift`, `Core/LanguageSetting.swift`,
  `Core/FlowError.swift`, `Core/Cloud*.swift`, `Core/CKSyncEngineTransport.swift`, `Assets.xcassets/`,
  `Localizable.xcstrings`, `ios/BabyTabsUITests/UITestSupport.swift`, `ios/Config/`, `ios/BabyTabs.xcodeproj`.
- Adding or editing a UI test: run its class and the classes of every screen it touches.
- Not sure which class covers a file: run the full suite.

## Gotchas

- Screenshotting the frontend with stubbed API responses (Playwright `page.route`): create the context with `serviceWorkers: 'block'` — the app registers its service worker in dev too, and its fetches bypass `page.route`, so the stubs never fire and the app redirects to `/login`.
- iOS (`ios/`): `xcodebuild test` without `-parallel-testing-enabled NO` clones the destination simulator for parallel testing and leaves the original shut down — `xcrun simctl boot <UDID>` again before `simctl install`/`launch`/screenshots.
- iOS (`ios/`): `BabyTabsUITests` run locally with zero Docker/backend using Debug launch arguments `-babytabs-reset-store`, `-babytabs-seed-sample`, and `-babytabs-seed-empty-baby` (see `ios/BabyTabs/Core/LocalSeed.swift` and `ios/BabyTabsUITests/UITestSupport.swift`).
- iOS String Catalog: give every key an explicit `en` unit, or no `en.lproj` is built and English lookups can fall back to another table.
- iOS XCUITest: pin the UI language per launch with `app.launchArguments += ["-babytabs-locale", "en"]` (UserDefaults argument domain); omit it on relaunch when verifying persisted language changes.
- `docker compose -p <name> run -d …` containers survive `docker compose -p <name> down`; remove them with `docker rm -f <id>` first.
- Factory GitHub token: `gh pr checks`, check-runs and statuses return 403; read CI through the Actions API instead: `gh api repos/<owner>/<repo>/actions/runs?head_sha=<sha>`, `…/actions/runs/<id>/jobs`, `…/actions/jobs/<id>/logs` (add `--allow-escape-sequences`), and `gh run download <id> -n ios-tests.xcresult` for the failing iOS bundles (`unit.xcresult`, `ui.xcresult`).
- The dev backend serves the PWA from `backend/BabyTabs.Api/wwwroot` only if it existed when the backend started: run `npm run build` in `frontend/` first, or restart the backend container after building (`GET /` answers 500 otherwise).
- iOS SwiftUI accessibility: a `GridRow`'s modifiers land on every cell, and an `accessibilityIdentifier` on a container overrides its children's unless it is `.accessibilityElement(children: .contain)`; check identifiers in the XCUITest hierarchy dump.
- iOS UI tests launch with `-babytabs-ui-test` (Debug only: no animations, no 1 Hz re-render of elapsed times, so the app goes idle) and `-babytabs-saved-delay 0.05` (the Saved confirmation returns to Today after 1 s otherwise); a test can pass a longer delay in `extraArguments` to read the confirmation.
- iOS UI test screenshots (`shot()`) are skipped when `TEST_RUNNER_BABYTABS_SKIP_SCREENSHOTS=1`, as in CI; run locally without it to export them as evidence.
- iOS `xcodebuild -only-testing` for a Swift Testing test needs the trailing `()` (`BabyTabsTests/SleepPredictionEngineTests/performance()`); without it 0 tests run and the command still succeeds. `-only-testing` doesn't prune `build-for-testing` either.
- iOS CI: keep it to one `xcode-27` job per PR; GitHub's hosted pool abandoned most jobs (not acquired within 15 min) when a PR asked for three at once.
- iOS XCUITest: SwiftUI `List` rows far off screen aren't in the hierarchy (not even `exists`); call `scrollTo(_:in:)` from `UITestSupport.swift` before querying or tapping them.
- iOS XCUITest: log sheets and drawers close by tapping Today above them (`dismissSheet` in `UITestSupport.swift`); Today's elements stay in the query tree under a sheet.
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
- iOS time-of-day UI tests and screenshots: start the app clock with `-babytabs-now <ISO8601>` (Debug only, `AppClock`) and seed with `-babytabs-seed-sleep-history <awake|asleep|pastWindow|evening|nightWaking|twoBabies>`; the simulator status bar still shows the real time.
- iOS UI test screenshots of a running timer with minutes on it: launch with `-babytabs-now` set N minutes in the past, start or switch, then relaunch (`.keepStore`) without it; the clock offset is read once per launch (`TrackingUITests.testBreastfeedDrawerScreenshots`).
- iOS `xcodebuild test` passes an environment variable to the tests only with the `TEST_RUNNER_` prefix (`TEST_RUNNER_BABYTABS_BACKTEST_JSON` arrives as `BABYTABS_BACKTEST_JSON`).
- iOS SwiftData (main actor): fetch `StoredEvent` with a `#Predicate` (and `fetchLimit`/`sortBy` for one row), never a bare `FetchDescriptor` filtered in Swift; a sync batch reads its events once through `CloudRecordMapper.EventLookup`, since a fetch per record also matches the batch's unsaved changes (O(changed rows) each). `StorePerformanceTests` guards both on an import-sized store.
