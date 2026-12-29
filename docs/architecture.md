# Architecture — BabyTabs

Design overview for the standalone iOS app. All state lives on-device in SwiftData inside an App
Group container and syncs across caregivers via CloudKit (`CKSyncEngine` + zone-wide `CKShare`).
There is no BabyTabs server.

For CloudKit record schemas, one-time signing and capability setup, Xcode Cloud / TestFlight
releases, the two-iPhone QA checklist, and troubleshooting, see
[`docs/cloudkit-setup.md`](./cloudkit-setup.md).

## 1. Targets and module layout

| Target / package | Location | Responsibility |
|---|---|---|
| `BabyTabs` | `ios/BabyTabs/` | SwiftUI app (`com.narvallabs.babytabs`): screens, `LocalStore`, CloudKit sync/sharing, reminders, sound player, baby monitor (§ 4), Live Activity controller, String Catalog (`Localizable.xcstrings`), and themes (`Theme/`, including Ultra-Dim Night Mode `\.palette`). |
| `BabyTabsCore` | `ios/Packages/BabyTabsCore/` | Foundation-only Swift package (plus CryptoKit for `MonitorKey`) with no Simulator dependency (`swift test` on macOS): domain value types, validation and edit rules, `AppTimeZone`, `BabyDays` (§ 3), `LeapSchedule`, `DevelopmentNotes`, `DailyDurationChartScale`, `WeightChartScale`, `SleepPatternStats`, `BreastfeedingStats`, `BreastfeedSegments`, `BreastRecommendation`, `NightSleepRule`, `SleepPredictionEngine`, `ReminderPlanner`, `NoiseGenerator`, the baby monitor rules (`MonitorSoundTrigger`, `MonitorSensitivity`, `MonitorMessage`, `MonitorMessageError`, `MonitorStationStatus`, `MonitorBattery`, `MonitorSession`, `MonitorBatteryWarning`, `MonitorKey`, `MonitorAudioOutbox`, `MonitorAlarmTone`), and `TodayViewModel`. |
| `BabyTabsWidgets` | `ios/BabyTabsWidgets/` | Widget extension (`com.narvallabs.babytabs.widgets`): sleep Live Activity, Dynamic Island, and Watch Smart Stack UI. Needs iOS 27 (the app: iOS 18), because the widget's button must run in the app (`allowedExecutionTargets`); before that the app starts no Live Activities. |
| `LiveActivityShared` | `ios/LiveActivityShared/` | Shared between the app and widget extension: `AppGroup`, `SleepActivityAttributes`, and `StopSleepLiveActivityIntent`. |
| `BabyTabsTests` | `ios/BabyTabsTests/` | Unit tests needing the app host (SwiftData, `LocalStore`, CloudKit mapper/conflict/sync/sharing, String Catalog formatters, theme tokens, `StorePerformanceTests`). |
| `BabyTabsUITests` | `ios/BabyTabsUITests/` | UI smoke (`BabyTabsCI` plan) and UI journeys (`BabyTabsFull` plan), offline via `-babytabs-disable-sync`. |
| `BabyTabsScreenshotTests` | `ios/BabyTabsScreenshotTests/` | Separate screenshot capture target (`BabyTabsScreenshots` plan), not run in CI. |
| `UITestSupport` | `ios/UITestSupport/` | Shared launch arguments, pinned clock, and synthetic seed helpers for UI and screenshot tests. |

## 2. Persistence and sync

- **SwiftData in the App Group container.** `LocalModels.swift` defines the persistent models
  (`StoredHousehold`, `StoredBaby`, `StoredEvent`, `StoredLeapMark`). `SharedStorage.openStore`
  opens `default.store` inside `group.com.narvallabs.babytabs` (`Library/Application Support`) so
  the app and `BabyTabsWidgets` read the same container. On first launch after adding the App Group,
  it copies, stages, verifies, and promotes any legacy sandbox store before deleting the old copy.
  A failed open surfaces `StorageRecoveryView` rather than falling back to an in-memory store.
- **Local-first facade.** `LocalStore` (`ios/BabyTabs/Core/LocalStore.swift` and
  `LocalStore+Writes.swift`) returns `Sendable` value types and disables `autosaveEnabled`. Every
  local write goes through `saveLocalChanges()`, which notifies registered observers (CloudKit sync
  upload and reminder rescheduling). Remote changes save the context directly so they are not
  echoed back to CloudKit.
- **Soft deletes.** Households, babies, events, and leap marks are tombstone-deleted (`deletedAt`)
  so deletions propagate cleanly across devices via CloudKit.
- **Per-iPhone preferences.** `LocalProfileStore` keeps device-local `UserDefaults` values that are
  never synced: caregiver display name, UI language, nap prediction visibility, Ultra-Dim Night Mode
  and schedule, reminder switches/times, *Time zone: Same as iPhone*, sleep sound player settings, and
  each baby's Sleep plan nap count and target bedtime.
- **CloudKit sync and sharing.** Each household maps to one custom zone (`household-<uuid>`) in
  the owner's private database, or the shared database for invited caregivers. One `CKSyncEngine`
  runs per database (`CKSyncEngineTransport` behind `CloudSyncTransport`), driven by
  `CloudSyncManager`, with deterministic conflict resolution (`CloudConflictResolver`). The app works
  fully offline when iCloud is unavailable. Details, record names, and troubleshooting live in
  [`docs/cloudkit-setup.md`](./cloudkit-setup.md).

## 3. Domain invariants

- **Calendar days default to `Europe/Stockholm`.** Instants are stored as UTC `Date`s, never local
  wall times. One constant owns the default IANA identifier:
  `AppTimeZone.id` in `ios/Packages/BabyTabsCore/Sources/BabyTabsCore/AppTimeZone.swift` (it appears
  nowhere else in Swift). A Stockholm day can be 23, 24, or 25 hours long across DST transitions, so
  day ranges are half-open (`start <= t && t < end`) with both bounds converted independently rather
  than adding 24 hours. Per-iPhone setting *Time zone: Same as iPhone* (off by default) switches
  `AppTimeZone.current` to the device's zone for days, clock times, and the sleep engine. Both
  `BabyTabsCore` tests and the Xcode test plans run with `TZ=Pacific/Auckland` to catch code that
  leaks `TimeZone.current`.
- **A baby's day is the calendar day, 00:00–24:00.** `BabyDay` and `BabyDays` in `BabyTabsCore` are the one
  place that decides how sleep counts on it; Today, the Sleep plan, Trends, the widgets and the Live
  Activity's nap number all ask them, so a date has the same minutes everywhere.
  - A sleep that crosses midnight is split: each day counts, lists and draws its own part (`BabyDay.part`),
    a running one up to now. One that ends exactly at 00:00 isn't on the next day. Reads for a day fetch the
    sleeps that overlap it, not those that start in it.
  - Night or nap is decided on the whole sleep (`NightSleepRule`, hand-marked sleeps included), and both
    parts keep it. The stored event is never split: edit, delete and "Saved" act on all of it.
  - `SleepTotals` sums raw lengths, rounds night and naps once each, and the total is those two added up.
  - Feeds, diapers and vitamin D belong, whole, to the day they start. Pauses between breastfeed segments
    count nowhere.
  - The day changes at midnight, asleep or not; bedtime and the night window don't move it. The widget's
    timeline has an entry at midnight.
  - The Sleep plan strip and Trends' pattern rows run 00–24. The strip goes on to the hour after a bedtime
    expected past midnight.
  - Trends' bars, pattern and 7-day average are per calendar day, a running sleep included. Its sentence and
    tiles are about whole nights: a night is all its pieces, belongs to the morning it ends, and counts once
    it is over and that date has passed. A day with no night logged had its night forgotten and is left out.
    Naps are averaged over every finished day with sleep, feeds over the finished days with a feed. Total is
    the night and nap averages added up. Running feeds and soft-deleted events are left out.
  - Trends' sentences compare the range with as many days before it (`PeriodChange`), and only when both
    have a night (or a feed) logged on at least half their days.
- **Predicted times are on 5-minute marks.** `SleepPredictionEngine.predict` rounds what it returns, so
  the Sleep card, the Sleep plan, reminders, widgets and the Live Activity show and act on the same
  time. Logged times and what the prediction learns from stay exact.
- **One active sleep per baby.** `LocalStore.startSleep` rejects starting another sleep while any
  non-deleted sleep for that baby has `endTime == nil`. Completed manual sleeps reject durations
  over 24 hours, future end times, and overlaps with another sleep.
- **Bottles, solids and diapers happen at one moment.** They can be logged or moved to any minute from the
  start of the baby's birth date to now; `LocalStore` rejects anything outside, later today included.
- **Solids have a size, not an amount.** The event `type` is `solids` and its `dataJSON`
  `{"size":"taste"|"small"|"large"}`. A missing or unknown size reads as no size, and editing the time or
  note leaves it as stored. App versions from before solids keep the event but don't show it.
- **One vitamin D dose per day.** `LocalStore.logVitaminD` rejects a second non-deleted dose on the
  same calendar day (matching either the `startTime` day range or stored `eventDate`). Deterministic
  CloudKit record names (`vitamind-<baby uuid>-<YYYY-MM-DD>`) ensure two offline devices logging on
  the same day converge through `CloudConflictResolver` (the earliest dose wins).
- **One running breastfeed per baby.** `LocalStore.startBreast` rejects starting a new feed only
  while the baby's *latest* breastfeed (by `startTime`) has `endTime == nil`, so an older orphaned
  unfinished session cannot permanently block logging.
- **Breastfeed timing is edited through segments.** Session duration and left/right split derive
  purely from `BreastFeedPayload.segments`, so `StoredEvent.startTime` and `endTime` are always
  re-derived from the first and last segment (no trailing padding when finishing from a pause).
  `BreastfeedSegments.validate` enforces non-empty, ≤ 20 segments, complete start/end,
  `endedAt >= startedAt`, strictly ordered and non-overlapping; gaps are pauses and count outside
  totals. `LocalStore+Writes.swift` additionally enforces timestamps within `[baby.birthDate, today]`.
- **Tracking preferences are presentation-only.** The seven `HouseholdPreferences` flags
  (`trackSleep`, `trackFeed`, `trackDiaper`, `trackVitaminD`, `trackDevelopment`,
  `vitaminDWarningEnabled`, `vitaminDWarningHour` in `0...23`) control what Today displays and
  whether/when an unlogged vitamin D dose warns. Writes never reject an event kind whose toggle is
  off, and hiding a kind deletes nothing.
- **Feed types are per iPhone.** `LocalProfileStore.shownFeedTypes` (never empty, not synced) only decides
  what the Feed sheet and the running breastfeed's "Log bottle" offer (`FeedTypeRules`).
- **Development origin and leap marks.** Both `LeapSchedule` and `DevelopmentNotes` resolve against
  the same origin: `baby.dueDate` when set, otherwise `baby.birthDate` (a due date more than
  `OnboardingRules.maxDueDateOffsetDays` (60) days from `birthDate` in either direction is rejected;
  preterm and post-term dates within 60 days are valid). Weekly notes are read-only with no state or
  sync. Only caregiver leap marks (`LeapMark`: `inProgress` / `completed`, leaps 1–10) are stored
  and synced under deterministic record names (`leap-<baby uuid>-<leap number>`), and a mark always
  beats the derived status. Leaps 9 and 10 have no stated duration; leap 9 runs until 10 opens, and
  leap 10 ends only when marked.

## 4. Baby monitor

Two iPhones of a household on the same network: one left in the baby's room (`BabyStation`), one listening
(`ParentStation`). The screens never use those names: they say "this iPhone", "the other iPhone" and
"Freja's room". `BabyMonitor`, owned by `AppSession`, gives this iPhone one role or none. There is
no server, and sound is never stored or logged.

- **Finding and encryption (`MonitorNetwork`).** Bonjour carries only a random name and a tag that the
  household's `MonitorKey` recognises. Connections use TLS 1.2 with that key as the pre-shared key.
  `StationFinder` looks at a station's baby and battery without taking its single listening slot;
  the same parent iPhone reconnecting replaces its old connection, another one is told it is busy.
- **Sound (`MonitorAudioBackend`).** Nothing is sent while the room is quiet. The parent confirms each
  piece it gets, so a slow network drops old sound instead of building up delay.
- **Reconnecting (`ParentStation`).** After 4 s without contact, or at once when the connection closes, the
  parent looks for the station: at its last address and with a new Bonjour search, side by side. A silent
  connection stays open meanwhile, and whichever is heard first carries on. From 4 s the screens say
  "Reconnecting to Freja's room". `MonitorLog` records why a connection ended and how long contact was gone.
- **Alarms (`MonitorNotifier`).** The parent alarms after 15 s without contact, or after 8 s with the
  microphone in the room paused. A tick that iOS held back lets waiting messages in before it decides. A "monitoring
  stopped" notification is always scheduled 18 to 28 s after the last contact, which iOS delivers if BabyTabs
  is suspended or killed.
- **One audio session (`SharedAudioSession`).** Sounds and the monitor activate and release
  `AVAudioSession` only through it. The iPhone in the room blocks Sounds.
- **Screens (`RoomSheet`, `BabyStationView`, `MonitorBanner`).** They only show the monitor's state and
  call it. `MonitorCondition` turns a `ParentStation` into the one status that `TodayFormat.monitorStatus` words the
  same way everywhere. The time of the last contact is set once, when contact is lost, so Today isn't redrawn
  by every message.
  Room levels are requested only while "Listening to Freja" is on screen. `MonitorSleep` starts and ends sleep
  for the monitored baby, whichever baby Today shows.

## 5. CI and release

- **PR CI (`.github/workflows/ci.yml`).** Runs on pull requests to `main`. `scripts` tests the CI scripts,
  `ios-changes` (`ubuntu-latest`) inspects the PR diff so docs- and Markdown-only PRs skip the macOS runner, and
  `ios` (`xcode-27`) runs `swift-format lint --strict`, `BabyTabsCore` tests, and either
  `BabyTabsUnit` or `BabyTabsCI` (unit tests and the UI smoke) depending on whether the diff touches
  UI-reachable paths. Keep iOS PR CI to a single `xcode-27` job (AGENTS.md § CI & linting).
- **Full UI tier (`.github/workflows/ios-full.yml`).** Runs the UI journeys (`BabyTabsFull`) on every push to
  `main` that touches UI-reachable paths, and by hand on any branch. Runs don't cancel each other.
- **Automatic reruns (`.github/workflows/rerun-macos-jobs.yml`, `scripts/rerun-macos-jobs.py`).** A job that
  never got a macOS runner is cancelled with zero steps and the annotation `The job was not acquired by Runner
  of type hosted even after multiple attempts`. When a `CI` or `iOS full` run ends red, `workflow_run` starts
  one Linux job that reruns only that macOS job, 5, 10, 20, 40 and 80 minutes after each cancellation. It
  keeps running until no run waits for a rerun or a runner (at most 5 h 45 min), so it needs no further event. Only
  one such job runs at a time and it handles every run; a start that has to wait may show as cancelled in the
  Actions list. A schedule and a manual start do the same as a backup; GitHub often drops scheduled starts and
  disables them after 60 days without repository activity. Reruns by hand count toward the five; after the
  fifth, the job summary says it gave up. It never reruns a run with a newer run on the same branch, a closed
  PR, an outdated commit, a deleted branch, or a run where a job failed, timed out or was cancelled for another
  reason, and leaves runs older than two days alone. It checks all of this again right before each rerun, and
  that the workflow is still enabled. It can write to Actions, so it runs only the script from `main`, never PR
  code. If GitHub changes the annotation text, nothing is rerun until `NOT_ACQUIRED` in the script is updated.
- **Release.** Xcode Cloud archives `main` and builds TestFlight Internal Testing builds using
  `ios/ci_scripts/ci_post_clone.sh` (which sets `DEVELOPMENT_TEAM` from `APPLE_TEAM_ID`). See
  [`docs/cloudkit-setup.md`](./cloudkit-setup.md#xcode-cloud-testflight-builds).
