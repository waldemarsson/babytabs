# Architecture & Image Publishing — BabyTabs

Design doc for the current runtime and image publishing flow. The runtime target is one NAS-hosted
container with persistent local SQLite storage.

## 1. Runtime shape — single container

One Docker image, one NAS-hosted container. SvelteKit 3 built static (`adapter-static`), emitted
straight into `backend/BabyTabs.Api/wwwroot` (no separate copy step — adapter-static's `pages`/
`assets` options point there directly, see `frontend/vite.config.ts`), served by .NET. Backend
owns `/api/*`; everything else falls to SPA `index.html` (client-side routing). The generated
`wwwroot` contents are gitignored; run `npm run build` in `frontend/` to (re)populate the
folder before running the backend (a fresh clone has no `wwwroot` until then).

SvelteKit 3 is not yet stable: `@sveltejs/kit` and `@sveltejs/adapter-static` are pinned to exact
prerelease versions in `frontend/package.json` (no `^`), deliberately, so an unrelated
`npm install` cannot move the framework under the app. Moving to 3.0.0 stable is its own change.

```
┌─────────────────────────────────────────┐
│ Container (NAS, port = $PORT/8080)       │
│                                           │
│   .NET app                               │
│    ├─ /api/*  → controllers/minimal API  │
│    └─ /*      → static SvelteKit build   │
│                  (SPA fallback index.html)│
└─────────────────────────────────────────┘
```

Rationale: one image, one deploy unit, one URL/origin (no CORS), and one local persistent
database volume.

## 2. Image publishing flow

```
GitHub repo (v* tag pushed)     ──> GitHub Actions (release.yml)
                                     │  GITHUB_TOKEN
                                     ▼
                        GitHub Container Registry (GHCR)
                        ghcr.io/waldemarsson/babytabs
                          ├── <tag>, <full-commit-sha>
                          └── latest (most recent release)
                                     │
                                     ▼
                         NAS pulls public linux/amd64 image
```

The release tag (and the matching full-commit-SHA tag) is the reproducible deployment reference.
`latest` is a convenience tag that points at the most recently pushed release; NAS deployments
should pin the release tag when reproducibility matters. The first publication can be
private depending on GitHub package settings. An administrator must set the GHCR package visibility
to **Public** in GitHub's package settings before the NAS can pull it anonymously.

## 3. Local development

`docker-compose.yml` at repo root brings up:

- `app` — the same single-container image (or a dev-mode equivalent), with
  `ConnectionStrings__Default` = `Data Source=/data/babytabs.db`.

One command: `docker compose up` → `curl localhost:<port>/api/v1/health/ready` returns `200` (default
ASP.NET Core health-check response), and the backend is ready.
`.devcontainer/` remains
the editor/codespace entry point and is untouched by this work; it may optionally shell out to
compose for a full-stack dev loop.

## 4. CI and release flow

**CI (`ci.yml`, on `pull_request` to `main`)** — no cloud auth. Not re-run on merge, to save
Actions minutes:
1. Setup .NET + Node.
2. Backend: `dotnet restore --locked-mode` (the lock files are authoritative — a stale one fails
   the build), `dotnet test --no-restore`, then `dotnet list package --vulnerable
   --include-transitive`, which fails the job on any advisory.
3. Frontend: `npm ci`, then `lint`, `format:check`, `check` (svelte-check), `test` (Vitest unit
   suite), and `build`.

**Release (`release.yml`, on push of a `v*` tag)** — merging to `main` builds nothing:
1. Fail unless the tag is `v<version>` or `v<version>-<suffix>`, where `<version>` is
   `frontend/package.json`'s `version`.
2. Log into GHCR using the repository `GITHUB_TOKEN` with `contents: write` and `packages: write`.
3. Build the single Dockerfile image for `linux/amd64` and publish
   `ghcr.io/waldemarsson/babytabs:<tag>`, `:<full-commit-sha>` and `:latest` with OCI metadata.
4. Create a GitHub release for the tag with generated notes.
5. The NAS pulls the public image and supplies a persistent local `/data` volume at runtime; NAS
   configuration and rollout are outside this repository.

```
PR to main   ──> ci.yml (build + test)
push v* tag  ──> release.yml
   version check → log into GHCR with GITHUB_TOKEN
   → build linux/amd64 image → push <tag>, <sha>, latest → GitHub release
```

## 5. Persistence — SQLite

The application runs as one instance on the NAS and stores its SQLite database at
`/data/babytabs.db` on a persistent local volume. SQLite uses WAL mode, foreign-key enforcement,
a 30-second busy timeout, and full synchronous durability. The database file must not be opened
remotely over SMB or NFS.

## 6. Stable contracts (recap)

- Health checks (versioned, split by concern):
  - `GET /api/v1/health/live` → `200` liveness (process up). **Also consumed by the SPA** — it is
    the reachability probe behind the offline recovery screen (§8), so it must stay anonymous and
    free of DB work. Requiring auth on it, or pointing the probe at `/health/ready` instead, would
    make every logged-out or DB-down state look like "server unreachable".
  - `GET /api/v1/health/ready` → `200` readiness (DB reachable); use it as the NAS container
    orchestrator readiness probe.
  - Both use the ASP.NET Core `MapHealthChecks` default response (plain-text status, e.g. `Healthy`).
- Auth endpoints (all under `/api/v1/auth/*`):
  - `GET /auth/antiforgery` — issues a CSRF request token (sets the HttpOnly antiforgery cookie; returns `{ token }` for the SPA to echo in `X-CSRF-TOKEN`).
  - `POST /auth/request-code` — emails a six-digit login code to the given address (creates the account on first use) and returns an empty body. **The response never carries the code, in any environment** — it reaches the user only through their mailbox. **Only the newest unconsumed code per email is valid**: requesting again silently deletes any prior unconsumed code for that address. A failed send returns `502` rather than a cheerful success, so a user is never left waiting for mail that will never arrive. Two independent limits, both answering `429`: per client IP (`RateLimit:LoginCodeRequest`, 5/60s), and per recipient address (`RateLimit:LoginCodeAddress`, 5/15min) so no one mailbox can be flooded by an attacker spreading requests across many source IPs. The address limit is enforced inside the endpoint rather than as a rate-limiting policy, because the address lives in the request body; it is counted whether or not the account exists, so it leaks nothing about which addresses are registered.
  - `POST /auth/verify` — exchanges `{ email, code }` for a signed-in session (sets the auth cookie); returns the same `MeResponse` as `GET /auth/me`. The email is required alongside the code because six digits are not unique across accounts. Every failure — unknown address, wrong code, expired, replayed, attempts exhausted — returns an identical `401`, so the endpoint reveals nothing about which addresses have accounts. Guarded by two independent brute-force controls: five failed attempts retire a code outright (`LoginCode:MaxAttempts`), and the endpoint is rate-limited per IP (`RateLimit:LoginCodeVerify`, 10/60s).
  - Codes are emailed rather than linked because BabyTabs is an installed PWA: on iOS a home-screen web app has its own storage container, so tapping a link in a mail client signs in *that* browser and leaves the installed app logged out. A typed code lands the session in whatever context the user started from. See `docs/runbook-resend-sending-domain.md` for the sending setup.
  - `POST /auth/logout` — ends the current session. Requires CSRF token (`X-CSRF-TOKEN` header).
  - `GET /auth/me` — returns `{ id, email, name, language, household }` for the current session (`name` is `null` until the user completes onboarding; `household` is `{ id, memberCount, babyCount }` or `null` pre-household). `401` when no session.
  - `PATCH /auth/me` — sets the authenticated user's display name and language together (`{ name, language }`, both required every call — this is a whole-profile replace, not the partial-update convention below). Trims `name`; rejects empty/whitespace-only. `language` must be one of the codes in the config-bound `SupportedLanguages` section (`BabyTabs.Api.Options.SupportedLanguagesOptions`, `["en", "sv"]` in `appsettings.json` — keep in sync with the frontend's registered locales in `frontend/src/lib/i18n/state.svelte.ts`). The stored value is authoritative for the UI language: the frontend adopts it on every `GET /auth/me` (`auth.ts`'s `adoptServerLocale`), so a signed-in user's language follows the account rather than the device. Requires CSRF token. Returns updated `MeResponse`.
- Household endpoints (all under `/api/v1/households/*`, require auth + CSRF where mutating):
  - `POST /households` — creates a new household for the current user; `409` if the user already belongs to one. Returns `HouseholdResponse` (id, inviteCode, members, babies, preferences).
  - `GET /households/current` — returns the current user's household snapshot (`HouseholdResponse`); `404` if none. `MemberResponse` includes `joinedAt`.
  - `PUT /households/current/preferences` — replaces the household's tracking preferences wholesale (`{ trackSleep, trackFeed, trackDiaper, trackVitaminD, trackDevelopment, vitaminDWarningEnabled, vitaminDWarningHour }`, all seven required — whole-object replace, so two caregivers editing at once resolve to last-write-wins). **An omitted boolean binds to `false` and switches that feature off** — which matters for a PWA whose service worker can serve a bundle predating a newly added toggle; `PutPreferences_Should_DisableOmittedToggle_When_RequestPredatesIt` pins it. `vitaminDWarningHour` is a Stockholm clock hour, `422` outside `0..23`; `404` if the caller has no household. Open to **every member, not just admins** — unlike invite rotation or member removal this configures the shared home screen, not the household's structure. Returns the full updated `HouseholdResponse`.
  - `POST /households/invite` — rotates the invite code (admin-only); returns `{ inviteCode }`. Invite codes have the form `XXXX-XXXX` (8 alphanumeric characters, hyphen-separated).
  - `POST /households/join` — joins a household by invite code (`{ code }`); `409` if already a member, `404` if code unknown, `422` (field `code`) if the code is missing or blank. TOCTOU-safe (serialized under a DB-level unique constraint). Returns `HouseholdResponse`.
  - `POST /households/leave` — the current user leaves their household; `409` if they're the sole member (must delete instead). If the leaver was admin and others remain, the remaining member with the earliest `joinedAt` is auto-promoted to admin atomically with the leave — a household always has exactly one admin whenever it has ≥1 member.
  - `DELETE /households/members/{userId}` — admin-only removal of another member; `403` if the caller isn't admin, `409` if `userId` is the caller's own (use leave instead). Removing a member only revokes membership — their previously-logged events are kept.
  - `DELETE /households` — deletes the household and cascades its babies + membership; only succeeds when the caller is admin **and** the sole remaining member (`403`/`409` otherwise).
- Baby endpoints (all under `/api/v1/babies/*`, require auth + CSRF where mutating):
  - `POST /babies` — adds a baby to the current user's household (`{ name, birthDate, dueDate?, avatarColor }`). Returns `BabyResponse` (id, name, birthDate, dueDate, avatarColor). `dueDate` is optional and nullable; it exists only to give the development timeline — weekly notes and leaps alike — its origin (see below), and is rejected with a `dueDate` field error when more than 60 days from `birthDate` in **either** direction — that far apart is a mistyped year. A due date *before* the birth date is valid and ordinary: that is a post-term baby.
  - `GET /babies/{babyId}` — returns `BabyResponse` for a baby the current user can access; `403` if the baby belongs to a different household.
  - `PATCH /babies/{babyId}` — updates the baby's profile (`{ name, birthDate, dueDate, avatarColor }` — whole-object replace, not the partial-update convention below, so an omitted or null `dueDate` **clears** a stored one); same membership check as `GET`. Returns updated `BabyResponse`.
  - `DELETE /babies/{babyId}` — removes a baby; same membership check as `GET`.
- `GET /babies/{babyId}/events?date=YYYY-MM-DD` — the timeline for one Stockholm day, newest first. It returns every event *overlapping* the day, not just those starting in it: a sleep or breastfeed that crossed midnight (or is still running) is listed on each day it touches, while instant kinds (bottle, diaper, vitamin D) appear only on the day they happened. Stored events are never split. Sleep and breastfeed rows carry a nullable `dayMinutes` — the minutes of that event inside the requested day (running sessions run to now, clamped to ≥ 0; breastfeed sums its segments, so pauses count on neither day, and rounds per side like `durationMinutes`, so a session wholly inside the day reads the same on both). It is `null` for instant kinds and on every other event response (mutations); the row's own `startTime`/`endTime`/`durationMinutes` stay the full session. Only sessions that started within 24 hours before the day's start are considered, so the filter stays a `StartTime` range seek on the existing index; an older session (running or finished) is deliberately absent from that day, which also keeps an orphaned never-finished breastfeed from appearing on every later day.
- `GET /babies/{babyId}/feeds/breast/history?endDate=YYYY-MM-DD&days=7|30|90` — returns an oldest-first, zero-filled daily breastfeeding history for the inclusive trailing range ending on the requested Stockholm date. Each `{ date, totalMinutes }` row totals completed breastfeed segments on that Stockholm day: each segment is split at every Stockholm midnight it crosses and each part counts on its own day (pauses between segments count on neither), summed raw and rounded once per day. Sessions that started up to 24 hours before the window are read too, so the window's first day gets its share of a session carried in from before it. Both query parameters are required; invalid query values return `422`.
- `GET /babies/{babyId}/sleep/history?endDate=YYYY-MM-DD&days=7|30|90` — same shape, validation (`422`) and baby-access rules as the breastfeeding history, for completed sleep. Each `{ date, totalMinutes }` row totals sleep on that Stockholm day, split at every Stockholm midnight a sleep crosses, summed raw and rounded once per day. Running (no `endTime`) and soft-deleted sleeps count for nothing, and the same 24-hour lookback applies. The frontend renders both histories with the shared `daily-duration-chart.ts` / `DailyDurationChart.svelte` under `/charts/breastfeeding` and `/charts/sleep`.
- **Tracking preferences are presentation, never authorization:** the seven `HouseholdPreferences` flags decide what the client's home screen offers — which status tiles and daily-summary rows render, and whether/when an unlogged vitamin D dose warns. They are carried on `HouseholdResponse` rather than served from their own endpoint so the home screen gets them on a request it already makes (`requireOnboardedBaby()` awaits `getCurrentHousehold()` on every load). **Event-write endpoints deliberately ignore them** — `POST /babies/{babyId}/sleep|bottle|breast|diaper|vitamin-d` keep succeeding for a type whose toggle is off, so a stale client, a deep link, or a caregiver already mid-flow never meets a new rejection. Adding an enforcement check would be a behavior change, not a hardening; `VitaminDEndpointsTests.PostVitaminD_Should_StillSucceed_WhenTheHouseholdHasVitaminDTrackingOff` guards this. Toggling a type off deletes nothing — its past events stay on the timeline and return in full when it is toggled back on. The columns carry database-level defaults (track everything, warn at 14:00), which is what migrates pre-existing households without a backfill.
- **JSON enum serialization:** all enum-typed fields in API responses and requests serialize as **camelCase strings** (e.g. `AvatarColor.Sage` → `"sage"`). This is a global convention — apply it to any new enum added to the API surface.
- **Development content is client-side; only leap marks are server-side.** Two catalogues ship as
  code rather than data: `frontend/src/lib/leap-schedule.ts` (the ten leaps and the age window each
  covers) and `frontend/src/lib/development-notes.ts` (52 weekly-then-monthly notes on what is
  changing). Correcting either is a release rather than a migration, and the backend holds no
  opinion about either framework. Both resolve against the same origin — `Baby.DueDate` when set and
  `BirthDate` otherwise, since a preterm baby's timeline shifts by however early they arrived — and
  both run on integer days from it, so every boundary is unit-testable. The `/development` screen
  says which origin it used rather than presenting a confidently wrong date.

  The server stores only what it cannot derive, and that is leap marks alone: `BabyLeapMarks` rows
  (`GET`/`PUT`/`DELETE /babies/{babyId}/leaps[/{leapNumber}]`), unique on `(BabyId, LeapNumber)` so
  re-marking updates rather than appends. A mark always beats the derived status. **Weekly notes are
  read-only and have no state at all** — nothing to mark, nothing to sync, no table — which is also
  what keeps them from reading as a checklist a baby could be failing. Leaps 9 and 10 have no stated
  duration: an open-ended leap runs until the next one opens, and leap 10 (having no successor)
  never ends by age alone, so it can outlive the note catalogue's last entry at day 761. Marks
  survive `trackDevelopment` being switched off — the one toggle gates the whole surface (the Today
  block and the `/development` screen), and hiding it deletes nothing.
- **Calendar days are `Europe/Stockholm`, resolved server-side:** instants stay UTC in storage and on the wire (`DateTimeOffset`, ISO-8601), but *which calendar day* an instant belongs to is always the Stockholm day — never the UTC day, never the device's. One constant owns this per side: `BabyTabs.Domain.Common.AppTimeZone` and `frontend/src/lib/app-timezone.ts`; the IANA id appears nowhere else in code. A Stockholm day is 23, 24 or 25 hours long, so day ranges are half-open (`>= start && < end`) with both bounds converted independently — never `start.AddDays(1)`. The zone must resolve at boot (`AppTimeZone.EnsureAvailable()` in `Program.cs`): missing tzdata is a startup failure, not a silent UTC fallback. The date crosses the wire as `YYYY-MM-DD` on `GET /babies/{babyId}/events?date=` and the optional `GET /babies/{babyId}/today?date=`; a client rendering both passes the *same* date to each, so a day-scoped summary figure and the timeline beneath it cannot describe different days when the two clocks disagree. Deliberately single-zone — the household is in Sweden and there is no per-user timezone setting. The iOS app is the one exception: Settings › Display & time › *Follow device timezone* (off by default, stored per iPhone) makes `ios/Packages/BabyTabsCore/Sources/BabyTabsCore/AppTimeZone.swift` resolve days and clock times in the device zone instead of Stockholm.
- **PATCH partial-update semantics** (first established by `PATCH /api/v1/events/{eventId}`): every request field is optional; `null` or omitted means "leave unchanged". `notes` is the one exception where an explicit empty string `""` clears the field (there is no separate "was this field provided" tracking — keeps DTOs as plain records). Apply this same convention to any future PATCH endpoint in this codebase — except `PATCH /auth/me` and `PATCH /babies/{babyId}` (see above), which require every field on every call, mirroring their POST/create counterparts.
- **One running breastfeed per baby:** `POST /babies/{babyId}/feeds/breast/start` answers `409` while the baby's *latest* breastfeed (by start time) has no `endTime` — finish it first. Only the latest counts: an older never-finished session already superseded by a later one is shown nowhere (not on Today, and outside the timeline's 24-hour lookback), so letting it block would leave no way forward. There is no database constraint behind the rule (unlike active sleep's unique index), because rows predating it may already hold superseded unfinished sessions; two starts racing each other can both succeed.
- **Breastfeed timing is edited through segments, never directly:** a breastfeed session's duration and left/right split are computed purely from `BreastFeedData.Segments`, so the event's own `StartTime`/`EndTime` are a window *around* those segments rather than an independent source of truth. Finishing a session re-derives both boundaries the same way, so a session finished from a paused state keeps no padding: the window ends at the last segment, not at the moment the caregiver got round to pressing finish. `PATCH /api/v1/events/{eventId}` therefore takes a `segments` array that replaces the list wholesale and re-derives both boundaries from the first and last segment; `startTime`/`endTime` stay rejected for every feed, which is what stops the window and the segments it spans from being moved into disagreement. Legal only for a **completed breastfeed** — a bottle feed, an active session, and every non-feed type reject `segments`. A replacement list must be non-empty (delete the event instead), at most 20 entries, all sides `left`/`right`, all segments closed, each `endedAt >= startedAt`, strictly ordered and non-overlapping, and every timestamp within `[baby.BirthDate, today]` in Stockholm days. Gaps between consecutive segments are pauses and stay legal — they sit inside the window but outside the totals, since totals only ever sum segments. The frontend mirrors every rule it can evaluate in `frontend/src/lib/breastfeed-segments.ts` to block a bad save without a round trip, **in the same order**, so a list breaking several reports the same error on both sides. Two rules are backend-only: the side check (the client offers a two-value toggle, not free text) and the date range (the client doesn't know the baby's birth date) — which is why the date range is validated *last*, after every mirrored rule, so it can only ever fire on a list the client already considered valid. The service stays authoritative.
- Routing: all API routes are versioned under `/api/v1/*`; the SPA fallback guards on the `/api`
  prefix, so any unmatched `/api/*` route 404s and all other paths serve `index.html`.
- Container listens on `$PORT`, defaulting to `8080`.
- Backend DB config key: `ConnectionStrings__Default` (set via compose env or NAS container env;
  value format: `Data Source=/data/babytabs.db` — WAL, busy timeout, and FK enforcement are
  applied per-connection by the runtime interceptor).

## 7. Backend layer boundary

`AppDbContext` (`BabyTabs.Infrastructure`) is `internal sealed` — the `BabyTabs.Api` project
cannot reference it directly and the compiler enforces this.

**Adding new database-touching behavior:** define the method on a domain service interface in
`BabyTabs.Domain`, implement it in `BabyTabs.Infrastructure` (injecting `AppDbContext`), register
the implementation in `BabyTabs.Infrastructure.DependencyInjection`, and inject the interface in
the Api endpoint handler. The Api layer only ever depends on the domain interface.

**Infrastructure concerns that cross the boundary** (startup/health, not domain behavior) have
thin public wrappers in `BabyTabs.Infrastructure`:

| Type | Namespace | Used by Api in |
|---|---|---|
| `DatabaseMigrationExtensions.MigrateDatabase(IServiceProvider)` | `BabyTabs.Infrastructure.Extensions` | `Program.cs` startup |
| `IDatabaseHealthChecker` / `EfDatabaseHealthChecker` | `BabyTabs.Infrastructure.Persistence` | `DatabaseReadyHealthCheck` |

**Cross-cutting ASP.NET Core services with no Api-side surface** (e.g. Data Protection key-ring
persistence) don't need a wrapper at all — register them inside `AddInfrastructure`, alongside
the existing `AddDbContext<AppDbContext>` call, using `AppDbContext` directly (e.g.
`services.AddDataProtection().PersistKeysToDbContext<AppDbContext>()`). `BabyTabs.Api` only ever
calls `AddInfrastructure()` once at startup and never references the underlying type, so this
doesn't need a public wrapper the way `IDatabaseHealthChecker` does. Follow this precedent for
future ASP.NET Core cross-cutting concerns that plug into `AppDbContext` (e.g. output caching,
session state) instead of poking a hole in the `internal` boundary for `BabyTabs.Api`.

**Integration tests** (`BabyTabs.Api.IntegrationTests`) receive an `[InternalsVisibleTo]` grant
from `BabyTabs.Infrastructure.csproj` so test helpers can seed data directly through
`AppDbContext`. `BabyTabs.Infrastructure.Tests` (unit tests for the `Email` internals — sender
registration, the Resend transport, and the login-code email copy) gets the same grant for the
same reason. No other project has it.

## 8. PWA — manifest, service worker, icons

**Approach:** manual `frontend/static/manifest.json` + `frontend/static/sw.js`; no Vite PWA
plugin. The service worker is registered in `app.html`.

**Cache strategy:**
- *Cache-first* for all app-shell assets, precached at install from `/precache-manifest.json` —
  a build artifact listing every `_app/immutable` JS/CSS file, written by
  `frontend/scripts/generate-precache-manifest.mjs` as the second half of `npm run build`.
  Individual asset failures don't abort the install (`Promise.allSettled`).
- *Fallback* when that manifest can't be read: the old behavior of scraping `/` and `/index.html`
  for asset URLs. That keeps a bad or missing manifest from leaving an empty cache, but it finds
  only the entry chunks — it does **not** get the app booting offline. The build fails rather than
  emit an empty manifest, so a real deploy should never rely on it.
- *Network-only* for every request matching `/api/**` — cached API responses would serve stale
  data, which is worse than a network error.
- *Navigation fallback* to `/` for offline document navigations (SPA routing).

**Why a build-time manifest:** SvelteKit code-splits per route, so the shell's own HTML references
the entry chunks and nothing else. Scraping it left every route the user hadn't already opened
uncached, which failed hard the moment the server was unreachable. The route chunks are reachable
only by walking a dynamic-import graph, so the build — which already knows the answer — writes the
list rather than the worker deriving it from ~95 minified files at install.

**⚠ Deploy requirement — bump `CACHE_NAME` on every deploy:** `sw.js` uses the constant
`CACHE_NAME = 'babytabs-shell-v2'`. Old caches are deleted on `activate` only when the name
differs from the current install. If `CACHE_NAME` is not changed between deploys, users with an
active SW will continue serving stale shell assets from the previous deploy. Increment the
version suffix (`-v1`, `-v2`, …) in `sw.js` for every production deployment. A TODO in `sw.js`
tracks automating this in CI/CD.

**Offline / unreachable-server behavior:** the app is reached from outside the household network
over a VPN, so the common failure is *this origin* being unroutable while the device's internet is
fine. `navigator.onLine` is `true` in that state and cannot detect it — `#lib/online.svelte.js` still
answers the different question it was built for (does the device have any connectivity, used to
disable timer actions). Reachability instead means "`/api/v1/health/live` answered", implemented in
`#lib/reachability.js`.

Two paths reach the same recovery screen (`#lib/components/UnreachableScreen.svelte`), because
neither can reach the other:
- `src/routes/+error.svelte` for anything SvelteKit's boundary catches, e.g. a failed route-chunk
  import. `src/hooks.client.ts` exists to preserve the real error message, which a production build
  otherwise replaces with the literal `"Internal Error"`. It does that **only** for errors thrown by
  app code (`kind: 'unknown'`). SvelteKit also routes its own errors through the hook — a 404 is
  `kind: 'framework'`, an `error()` call is `kind: 'app'` — and those already carry a safe message,
  so the hook returns no `message` for them and SvelteKit's own is inherited. Returning one there
  overwrites a 404's `"Not Found"` with an empty string, which is how the error screen ends up
  reading `404 · No further detail`.
- `src/routes/+layout.svelte`, via the `#lib/unreachable.svelte.js` flag, for the route guards — their
  failures are rejected promises inside component lifecycle, which no error boundary sees.

Verifying this by hand needs the production origin (the backend serving `wwwroot`), **not**
`vite dev`: with the backend stopped, the dev server answers `/api` itself with a proxy error, so
the failure looks like a server that replied, `isNetworkError` is correctly `false`, and the guards
redirect to `/login` instead of raising the outage screen. That is a dev-proxy artifact, not a bug.

Error wording is only ever a hint (it varies per browser engine); both paths confirm with a live
probe before showing the outage screen. Recovery is a full `location.reload()`, never `goto()` — a
failed dynamic import is cached by the module registry, so a client-side navigation re-runs the
same failure, which is why the app previously had to be force-quit.

**Icon regeneration (`sips` — macOS only):** the icon set (`icon-192.png`, `icon-512.png`,
`icon-512-maskable.png` in `frontend/static/icons/`) was generated from `frontend/static/icon.png`
using the macOS-built-in `sips` tool. `sips` is not available on Linux/CI. To regenerate icons
on a non-macOS machine use any equivalent tool (e.g. `sharp`, ImageMagick `convert`, or Squoosh)
to resize `icon.png` to 192×192 and 512×512; use the 512×512 output for both the `any` and
`maskable` icon entries in `manifest.json`.
