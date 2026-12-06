# iOS roadmap

A native SwiftUI client for BabyTabs, built by the software factory one milestone at a time. File
each milestone as one Multica issue in **Plan** only after the previous one passed QA; the Planner
splits within a milestone when `factory-spec` says so.

The issue texts to paste into Multica are in [`ios-issues.md`](./ios-issues.md).

## Decisions

| Decision | Chosen |
|---|---|
| Backend | The existing .NET API, unchanged unless a milestone needs it. No data migration |
| Code | `ios/` in this repo, so one PR can change the API and the app together |
| Users and install | The owner only, from Xcode with a free personal team (builds expire after 7 days). No TestFlight, no App Store |
| PWA | Keeps running against the same API until the iOS app reaches parity; then frozen. R10/R12 on hold |
| Target | iOS 27 only, iPhone, Swift 6, SwiftUI, Swift Testing + XCUITest |
| Look | Direction D (SWF-24/25, mockup in `ios/Mockups/BabyTabsMockups/DirectionD.swift`): dark only, SF Pro, the handoff's grey surfaces with a color per kind; Today logs through a bottom quick-action bar and sheets. Screens D didn't redesign keep the handoff's (`frontend/design_handoff_babytabs/`) layouts |
| Languages | `en` and `sv` in a String Catalog; the account's `language` wins, as in the PWA |
| API client | Hand-written `Codable` + `URLSession`; no generated client, no third-party packages |
| Auth | The PWA's flow as is: emailed code, `babytabs_auth` cookie (30 days, sliding) in `HTTPCookieStorage`, CSRF token from `GET /auth/antiforgery` echoed in `X-CSRF-TOKEN` |
| Days | `Europe/Stockholm` calendar days, mirroring `app-timezone.ts`; the server stays authoritative |

**Free personal team limits:** no push notifications or iCloud; app groups and widgets may also be
unavailable. Live Activities started on the device need no push. Check each capability before
planning a milestone around it.

## How the factory tests it

Agents run the backend with `docker compose up` on the factory and the app in the simulator against
`http://localhost:8080` (the simulator shares the Mac's network). In development
`LoggingEmailSender` writes login codes to the backend log, so agents sign in without mail. Evidence
is simulator screenshots per `stack-swift`.

## I0 — Project skeleton (owner)

Xcode can't be scripted into a new project, so this one is yours, on a Mac with Xcode 27:

- File → New → Project → iOS App, product name `BabyTabs`, SwiftUI, Swift Testing, *Include
  Tests* on, saved as `ios/` in this repo. Folders stay synchronized groups (Xcode's default), so
  added files don't touch `project.pbxproj` and parallel PRs don't conflict there.
- Deployment target iOS 27, bundle id of your choice, signing with your personal team.
- Commit and push on a branch, merge.

**Gate:** `xcodebuild test` passes on the factory (a Chores issue can check this).

## I1 — Foundation

- macOS CI job in `ci.yml`, run only when `ios/**` changes: build and test on a simulator.
- Theme from the handoff's design tokens (colors, type, spacing, corner radii).
- String Catalog with `en` and `sv`; language follows the account.
- Configuration: API base URL per build configuration (Debug: local backend; Release: the NAS
  URL reached over WireGuard).
- API client core: cookies, CSRF token, ISO-8601 dates, error mapping (401 → signed out, 429,
  502, unreachable).
- Stockholm-day helper with the DST cases from `app-timezone.ts`'s tests.

**Gate:** unit tests for the client against a stubbed `URLProtocol`; CI green on the PR.

## I2 — Sign-in and onboarding

Email → code → session; name and language; create or join a household by invite code; add the
first baby; sign out. Session survives an app restart.

**Gate:** XCUITest of the whole flow against the local backend, with screenshots per step.

## I3 — Today, read-only

Status tiles, daily summary and timeline for the selected baby and day, honoring the household's
tracking preferences; pull to refresh; empty state.

**Gate:** screenshot of Today with seeded data matching the PWA's Today for the same data.

## I4 — Quick logging

Sleep start/stop (running timer from server timestamps), bottle, diaper, vitamin D.

**Gate:** each flow by XCUITest; a sleep started in the PWA shows as running in the app.

## I5 — Breastfeeding

Start with the suggested side, switch, pause, resume, finish; the running session from either
client.

**Gate:** XCUITest of a session with a switch and a pause; totals match the PWA.

## I6 — Edit and delete

Edit any event; breastfeed segments with the same rules and error order as
`breastfeed-segments.ts`; delete.

**Gate:** tests for every segment rule; screenshot of each error.

## I7 — Growth and charts

Weight entries and list; weight, breastfeeding and sleep charts with Swift Charts.

**Gate:** screenshots of each chart with seeded data.

## I8 — Settings and development

Account, household (members, invite code, leave/remove/delete), babies, tracking preferences;
development leaps.

**Gate:** XCUITest per settings area.

## I9 — Unreachable server

The PWA's offline/unreachable behavior (`architecture.md` §8) natively: detect an unreachable API
(VPN off) versus no internet, show the right screen, recover when it comes back.

**Gate:** screenshots of both states and the recovery; parity decision for the PWA.

## Later

- Live Activity for a running sleep or breastfeed (local, no push).
- Widgets, if the personal team allows app groups.
- TestFlight for the other caregiver: needs the Apple Developer Program; signing from CI.
