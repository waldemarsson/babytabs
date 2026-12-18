# CloudKit sync & sharing: setup and release checklist

BabyTabs keeps every household in the iPhone's local SwiftData store and syncs it through
CloudKit (`CKSyncEngine`). Caregivers are invited with a native iCloud share (`CKShare`) of the
household's record zone. There is no BabyTabs server.

| | |
|---|---|
| Bundle ID | `com.narvallabs.babytabs` |
| iCloud container | `iCloud.com.narvallabs.babytabs` (`CloudSyncManager.containerIdentifier`) |
| Entitlements | `ios/BabyTabs/BabyTabs.entitlements`: CloudKit, the container, `aps-environment`, App Group `group.com.narvallabs.babytabs` |
| Widget extension | `BabyTabsWidgets` (`com.narvallabs.babytabs.widgets`, embedded in `BabyTabs.app/PlugIns/`): the sleep Live Activity; `ios/BabyTabsWidgets/BabyTabsWidgets.entitlements` has the same App Group |
| Info.plist | `ios/BabyTabs/Info.plist` (one file for Debug and Release): `CKSharingSupported` (invite links open the app), `UIBackgroundModes` → `remote-notification` (silent sync pushes), `ITSAppUsesNonExemptEncryption` = `NO` (TestFlight skips the export compliance question), `NSSupportsLiveActivities`, URL scheme `babytabs` (a tapped Live Activity opens `babytabs://sleep/<baby id>`) |
| Privacy manifest | `ios/BabyTabs/PrivacyInfo.xcprivacy`: no tracking, no collected data, `UserDefaults` with reasons `CA92.1` and `1C8F.1`; `ios/BabyTabsWidgets/PrivacyInfo.xcprivacy`: no tracking, no collected data, `UserDefaults` with reason `1C8F.1` |
| Signing | `DEVELOPMENT_TEAM` is `""` in git; Xcode Cloud sets it from `APPLE_TEAM_ID` (`ios/ci_scripts/ci_post_clone.sh`) |

## How it fits together

- **Zones.** Each household is one custom zone, `household-<household uuid>`, in the owner's
  **private** database. A caregiver it is shared with sees the same zone in their **shared**
  database. One `CKSyncEngine` runs per database (`CKSyncEngineTransport`); its state is saved in
  Application Support (`CloudSync/sync-state-<private|shared>.json`), so a relaunch fetches only
  what changed. A missing or corrupt state file means one full fetch; nothing local is lost.
- **Sharing.** *Invite caregivers* (Settings → Household) creates a zone-wide share
  (`CKShare(recordZoneID:)`) once and opens Apple's share sheet (private invites, read-write). Every
  baby, event and leap mark in the zone is shared, including future ones. The share sheet also
  removes caregivers and stops sharing.
- **Accepting.** Tapping an invite opens BabyTabs (`SceneDelegate`). With no babies of its own the
  app switches straight to the shared household and drops the empty local one; with babies it asks
  first and keeps them on the device.
- **Leaving / deleting.** A caregiver's *Leave shared household* removes them from the share and
  clears their local copy. The owner's *Delete household* deletes the zone. CloudKit can't move
  ownership, so every caregiver loses access at once (the alert says so).
- **Without iCloud** (signed out, restricted, storage full) the app works fully offline. Settings
  shows the sync state, and pending changes upload when iCloud is back.
- **Conflicts** resolve the same way on every device (`CloudConflictResolver`): the earliest
  vitamin D dose of the day wins, the latest leap mark wins, breastfeed segments from both sides
  are merged, and everything else is last-edit-wins.
- **Off switch.** The launch argument `-babytabs-disable-sync` turns sync off, and unit tests run
  with it off as well. UI tests pass it by default because test simulators have no iCloud account.
  Logs: subsystem `com.narvallabs.babytabs`, categories `CloudSync` and `CloudSharing` (Console.app).

## Schema

CloudKit's **Production schema is append-only**: record types and fields can be added but never
renamed, retyped or removed. The names below are final (`CloudSchema` in
`ios/BabyTabs/Core/CloudRecordMapper.swift`). To change one, add a new field and migrate in code.
`ios/cloudkit-schema.ckdb` declares the same schema for `cktool`; add new fields there too
(`CloudKitSchemaFileTests` fails when the mapper writes a field the file lacks).

| Record type | Record name | Fields |
|---|---|---|
| `Household` | `household-<uuid>` | `createdAt`, `updatedAt`, `deletedAt` (Date); `trackSleep`, `trackFeed`, `trackDiaper`, `trackVitaminD`, `trackDevelopment`, `vitaminDWarningEnabled`, `vitaminDWarningHour` (Int64) |
| `Baby` | `baby-<uuid>` | `householdId`, `name`, `birthDate`, `dueDate`, `avatarColor` (String); `createdAt`, `updatedAt`, `deletedAt` (Date) |
| `BabyEvent` | `event-<uuid>`; vitamin D: `vitamind-<baby uuid>-<YYYY-MM-DD>` | `eventId`, `babyId`, `type`, `notes`, `loggedByName`, `eventDate`, `data` (JSON payload) (String); `startTime`, `endTime`, `createdAt`, `updatedAt`, `deletedAt` (Date) |
| `BabyLeapMark` | `leap-<baby uuid>-<leap number>` | `babyId`, `mark`, `markedByName` (String); `leapNumber` (Int64); `markedAt`, `updatedAt`, `deletedAt` (Date) |

Deletes are tombstones (`deletedAt`), so they reach every device. Vitamin D and leap mark names are
derived from what they mean, not from a random ID. Two phones logging the same dose offline then
write to the same record and go through conflict resolution instead of both being kept. Sync only
reads zone changes, so no query indexes are needed.

## One-time owner setup

1. **Team ID, locally only.** In Xcode, select the BabyTabs target → Signing & Capabilities → pick
   your team. Don't commit it: `DEVELOPMENT_TEAM` stays `""` in the repo (see `AGENTS.md`).
   Put the override in the gitignored `Local.xcconfig`, or keep the change uncommitted.
2. **Capabilities.** With automatic signing, Xcode registers the iCloud (CloudKit) and Push
   Notifications capabilities and the `iCloud.com.narvallabs.babytabs` container on the first
   signed build. If it doesn't, add them under Signing & Capabilities and tick the container.
3. **Create the Development schema** from `ios/cloudkit-schema.ckdb`, no app run needed. In
   CloudKit Console create a **Management Token** (account menu → Tokens), save it once with
   `xcrun cktool save-token --type management`, then from `ios/`:

   ```bash
   xcrun cktool import-schema --team-id <TEAM_ID> \
     --container-id iCloud.com.narvallabs.babytabs \
     --environment development --validate --file cloudkit-schema.ckdb
   ```

   Saving records from a Debug build isn't a substitute: CloudKit only creates fields that were
   non-nil on save, so `deletedAt`, `dueDate` or `notes` can be missed.

   The file includes the CloudKit-managed share type `cloudkit.share` (with its `cloudkit.title`
   field), which invites need and Production can't create on the fly. No Debug-build invite is
   needed to seed it. Keep it in the file: once Development has it, an import without it fails
   (see Troubleshooting).
4. **Deploy to Production.** In [CloudKit Console](https://icloud.developer.apple.com/) open the
   container, then Schema → *Deploy Schema Changes…* → confirm. Then switch to **Production** and
   check Schema → Record Types lists all four record types with their fields (table above) **and**
   `cloudkit.share`. TestFlight and App Store builds use Production; without this step they fail
   every save with "record type not found", and without `cloudkit.share` every invite fails (see
   Troubleshooting).
5. After any release that adds a field or record type, repeat steps 3 and 4.
6. **App Group and widget extension** (once, before the first signed build with SWF-73). In
   [Certificates, Identifiers & Profiles](https://developer.apple.com/account/resources/identifiers/list):
   - Identifiers → **+** → App Groups → register `group.com.narvallabs.babytabs`.
   - Identifiers → `com.narvallabs.babytabs` → tick **App Groups** → Configure → select the group.
   - Identifiers → **+** → App IDs → App → register `com.narvallabs.babytabs.widgets` with **App
     Groups** → the same group.

   Local automatic signing does this on the first signed build if your team can; Xcode Cloud
   needs it registered first or the archive fails to sign the extension. The store and settings
   move into the group on first launch (`SharedStorage`), so the group must stay the same.

## Xcode Cloud: TestFlight builds

Xcode Cloud archives `main` and hands each build to the TestFlight **Internal Testing** group.
Signing in the cloud doesn't use step 1: the repo has no team, so the workflow gives it one
through a secret variable that `ios/ci_scripts/ci_post_clone.sh` writes into the cloud's own
clone of `project.pbxproj` right after checkout. Nothing is pushed back to git.

Create the workflow once, in Xcode (Integrate → Create Workflow…) or App Store Connect
(BabyTabs → Xcode Cloud → Manage Workflows):

1. **Product and project:** the `BabyTabs` app, project `ios/BabyTabs.xcodeproj`, scheme `BabyTabs`.
   Grant Xcode Cloud access to the GitHub repository when asked.
2. **Environment:** Xcode 27.2, latest macOS.
3. **Environment variables:** add `APPLE_TEAM_ID` with your 10-character Team ID (Apple Developer
   → Membership) and tick **Secret**. The script fails the build if it is missing or not 10
   uppercase letters/digits, and never prints it.
4. **Start conditions:** Branch Changes on `main`, with Files and Folders → `ios/` so web-only
   commits don't build. Or, to release on purpose only, Tag Changes matching `ios-v*`.
5. **Actions:** Archive – iOS, scheme `BabyTabs`, deployment preparation **TestFlight (Internal
   Testing Only)**.
6. **Post-actions:** TestFlight Internal Testing → your internal group.

Xcode Cloud numbers builds itself (`CI_BUILD_NUMBER`), so the build number in the project stays
`1`; bump `MARKETING_VERSION` for a new visible version. App Store Connect needs the app record
and the internal group to exist first, and the CloudKit Production schema (step 4) must be
deployed before testers use the build.

To check the script locally without touching your checkout, run it against a copy:

```bash
tmp=$(mktemp -d) && mkdir -p "$tmp/ios/BabyTabs.xcodeproj"
cp ios/BabyTabs.xcodeproj/project.pbxproj "$tmp/ios/BabyTabs.xcodeproj/"
CI_PRIMARY_REPOSITORY_PATH="$tmp" APPLE_TEAM_ID=ABCDE12345 ios/ci_scripts/ci_post_clone.sh
grep -c 'DEVELOPMENT_TEAM = ABCDE12345;' "$tmp/ios/BabyTabs.xcodeproj/project.pbxproj"   # 10
```

## TestFlight: two-iPhone QA checklist

Use two iPhones signed in to **different** Apple IDs (A = owner, B = caregiver), both with
iCloud Drive on and the TestFlight build installed. TestFlight builds expire after **90 days**;
upload a fresh build before then or testers can't open the app.

1. **A:** onboard, add a baby. Settings → Household shows *iCloud sync · On*.
2. **A:** *Invite caregivers* → send the link to B (Messages). A lists B as invited.
3. **B (fresh install, no babies):** tap the link. BabyTabs opens (asking B's name first on a
   fresh install) on A's household and baby, with no switch prompt. Settings → Household shows *Shared by* A and *Leave shared household*.
4. **A:** start a sleep, start a breastfeed, log a diaper. **B** shows all three on Today within
   seconds while in the foreground (otherwise on next open).
5. **B:** stop the sleep, switch breast side, log vitamin D. **A** shows the same.
6. **Offline conflict:** both phones in Airplane Mode, both log vitamin D, both back online. Both
   end up with one dose, the earlier one.
7. **B with own data:** on a third account or after reinstalling B, add a baby first, then open the
   invite. A *Switch to the shared household?* prompt appears and *Keep mine* keeps B's baby.
8. **Leave:** B → *Leave shared household*. B returns to onboarding; A still has everything.
9. **Remove / stop sharing:** re-invite B, then A removes B in the share sheet. On B's next sync
   it shows *You no longer have access to the shared household* and clears it.
10. **Owner delete:** A → *Delete household*. The alert warns that caregivers lose access; after
    confirming, B loses the household on next sync.
11. **Signed out:** sign out of iCloud on B. The app still logs locally, and Settings shows *Sign in
    to iCloud to sync & share* with *Invite caregivers* disabled.
12. **Reminders follow the other phone:** on A, Settings → *Nap heads-up* and *Vitamin D reminder*
    on (allow notifications), with B on the same household. Lock A. **B** starts a sleep: A's nap
    heads-up never fires (or its banner disappears). **B** logs vitamin D: A gets no vitamin D
    reminder today. Cancellation rides on CloudKit's silent push, which iOS may delay or drop (Low
    Power Mode, force-quit app); then A's reminder can still fire and is cleared on A's next open.

## Cutover: moving the NAS history into the app

A one-time move of everything the NAS server holds (babies, preferences, sleeps, feeds, diapers,
vitamin D, weights, leap marks) into the app. The server keeps running untouched until you're
done; nothing is deleted. Do it on the owner's iPhone **before** inviting the second caregiver, so
the invite shares the full history.

1. **Take a consistent copy of the database.** The server's SQLite file runs in WAL mode, so recent
   writes may still sit in `babytabs.db-wal`; copying only `babytabs.db` can lose them. Either:
   - with the `sqlite3` CLI on the NAS host, back up the file inside the `babytabs-data` volume:
     `sqlite3 <volume-path>/babytabs.db ".backup babytabs-backup.db"`, or
   - stop the container (`docker compose stop`), copy `babytabs.db`, `babytabs.db-wal` and
     `babytabs.db-shm` together into one folder, then start it again (`docker compose start`).

   Keep the copy off the repo: `*.db` and `babytabs-export*.json` are gitignored for a reason.
2. **Export it to JSON** (Python 3.9+, standard library only, macOS or the NAS):
   `python3 scripts/export-nas-sqlite.py babytabs-backup.db -o babytabs-export.json`
   The script opens the copy read-only and prints what it exported: babies, a count per event type,
   the first and last event, how many soft-deleted events it left out, and warnings for any legacy
   row it had to fix or skip. A database with more than one household lists them; rerun with
   `--household-id <uuid>`.
3. **Move the file to the iPhone** with AirDrop (save it to Files) or iCloud
   Drive.
4. **Import.** Fresh install: enter your name, then tap *Import backup* under *Add baby* (no
   placeholder baby needed). Already set up: Settings → Household → *Import backup*. Pick the JSON;
   the preview lists the babies, every count and the date range. Check them against the script's
   summary, then tap *Import*. The household takes the server's tracking and vitamin D settings.
5. **Verify** against the live PWA: Today for the last day, the 7/30/90-day sleep and breastfeeding
   charts, the weight list and the development marks.
6. **Invite the second caregiver** (TestFlight checklist step 2). Imported records upload to iCloud
   in the background and reach them like anything logged on the phone.

Importing again is safe: records keep their server UUIDs and anything already on the phone is
skipped, never duplicated or overwritten (a vitamin D dose or leap mark already logged for the
same day or leap counts as present). A file in another format, or with a bad value, is rejected
before anything is written.

## Troubleshooting

- **Nothing syncs in TestFlight but Debug works:** the Production schema wasn't deployed (step 4).
- **"Could not open sharing. Please try again." on *Invite caregivers* in TestFlight:** usually
  `cloudkit.share` is missing from the Production schema. CloudKit Console → Logs (Production)
  shows a `RecordSave` with `overallStatus: "USER_ERROR"`, `error: "BAD_REQUEST"` and
  `returnedRecordTypes: "_pcs_data"`. Re-import `ios/cloudkit-schema.ckdb` and deploy again
  (steps 3 and 4).
  The app logs the CloudKit error code and the per-record cause under category `CloudSharing`
  (Console.app, filter on subsystem `com.narvallabs.babytabs`).
- **`import-schema` fails with "invalid attempt to delete cloudkit managed record type":** the
  file is missing a CloudKit-managed type that Development has (`Users`, `cloudkit.share`, or one
  CloudKit added later). Export the Development schema (`xcrun cktool export-schema --team-id
  <TEAM_ID> --container-id iCloud.com.narvallabs.babytabs --environment development --output-file
  dev.ckdb`), copy the missing `RECORD TYPE` block into `ios/cloudkit-schema.ckdb` and import again.
- **"Storage full" in Settings:** the owner's iCloud storage is full. Everything stays on the
  phone and uploads once space is freed.
- **Invite link opens Safari/Files instead of BabyTabs:** the build lacks `CKSharingSupported`, or
  the receiving phone has an older build installed.
- **Xcode Cloud fails in `ci_post_clone.sh`:** the log names the cause. *APPLE_TEAM_ID is not set*
  or *must be 10 uppercase letters or digits*: fix the workflow's secret variable. *No
  `DEVELOPMENT_TEAM = "";` lines*: someone committed a team ID or Xcode rewrote the setting; put
  `DEVELOPMENT_TEAM = "";` back in every target. The script must stay executable
  (`git update-index --chmod=+x ios/ci_scripts/ci_post_clone.sh`) or Xcode Cloud skips it.
- **Xcode Cloud signing fails with "requires a development team":** `ci_post_clone.sh` didn't run;
  it must sit in `ios/ci_scripts/`, next to `BabyTabs.xcodeproj`.
