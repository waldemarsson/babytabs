# CloudKit sync & sharing: setup and release checklist

BabyTabs keeps every household in the iPhone's local SwiftData store and syncs it through
CloudKit (`CKSyncEngine`). Caregivers are invited with a native iCloud share (`CKShare`) of the
household's record zone. There is no BabyTabs server.

| | |
|---|---|
| Bundle ID | `com.narvallabs.babytabs` |
| iCloud container | `iCloud.com.narvallabs.babytabs` (`CloudSyncManager.containerIdentifier`) |
| Entitlements | `ios/BabyTabs/BabyTabs.entitlements`: CloudKit, the container, `aps-environment` |
| Info.plist | `CKSharingSupported` (invite links open the app), `UIBackgroundModes` → `remote-notification` (silent sync pushes) |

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
3. **Create the Development schema.** Run a signed Debug build on a device or a simulator that is
   signed in to iCloud. In the app, add a baby and log one of each: sleep, breastfeed, bottle,
   diaper, vitamin D, weight, and a leap mark. Then open Settings → Household and tap *Invite
   caregivers* once, so the share record type is created too. CloudKit creates the record types in
   the **Development** environment on first save.
4. **Deploy to Production.** In [CloudKit Console](https://icloud.developer.apple.com/) open the
   container, then Schema → *Deploy Schema Changes…* → confirm. Check that all four record types and
   their fields (table above) are listed. TestFlight and App Store builds use **Production**; without
   this step they fail every save with "record type not found".
5. Repeat step 4 after any release that adds a field or record type.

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

## Troubleshooting

- **Nothing syncs in TestFlight but Debug works:** the Production schema wasn't deployed (step 4).
- **"Storage full" in Settings:** the owner's iCloud storage is full. Everything stays on the
  phone and uploads once space is freed.
- **Invite link opens Safari/Files instead of BabyTabs:** the build lacks `CKSharingSupported`, or
  the receiving phone has an older build installed.
