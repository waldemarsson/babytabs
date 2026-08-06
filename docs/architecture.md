# Architecture & Deploy-Flow — BabyTabs

Design doc for foundation. Reference for `docs/foundation-roadmap.md`. Names/contracts here
are binding for T2–T11.

## 1. Runtime shape — single container

One Docker image, one Cloud Run service. SvelteKit built static (`adapter-static`), emitted
straight into `backend/BabyTabs.Api/wwwroot` (no separate copy step — adapter-static's `pages`/
`assets` options point there directly, see `frontend/vite.config.ts`), served by .NET. Backend
owns `/api/*`; everything else falls to SPA `index.html` (client-side routing). The generated
`wwwroot` contents are gitignored; run `npm run build` in `frontend/` to (re)populate the
folder before running the backend (a fresh clone has no `wwwroot` until then).

```
┌─────────────────────────────────────────┐
│ Container (Cloud Run, port = $PORT/8080) │
│                                           │
│   .NET app                               │
│    ├─ /api/*  → controllers/minimal API  │
│    └─ /*      → static SvelteKit build   │
│                  (SPA fallback index.html)│
└─────────────────────────────────────────┘
```

Rationale: one image, one deploy unit, one URL/origin (no CORS), cheapest Cloud Run
footprint, scales to zero when idle.

## 2. GCP resource graph

```
GitHub repo (CI passes on main) ──> GitHub Actions (deploy.yml, workflow_run)
                                     │  WIF (keyless, id-token: write)
                                     ▼
                         google-github-actions/auth ──> short-lived GCP creds
                                     │
                       ┌─────────────┴───────────────────┐
                       ▼                                 ▼
               Artifact Registry                  gcloud run deploy
               `babytabs`                         (image swap only,
                 │  (push SHA + latest tags)       no terraform)
                 │                                        │
                 └──────────image:SHA────────────────────>│
                                                          ▼
                                          ┌───────────────────────────────┐
                                          │ Cloud Run service `babytabs`   │
                                          │  min_instances=0, port 8080    │
                                          │  env ConnectionStrings__Default │
                                          │   <- Secret Manager             │
                                          └──────────────┬─────────────────┘
                                                         │ (network/SSL)
                                                         ▼
                                          Neon Postgres (external managed service)
                                          (secret `babytabs-db-url` holds conn string)
```

Fixed names (must match across all tasks):
- Artifact Registry repo: `babytabs`
- Cloud Run service: `babytabs`
- Secret Manager secret: `babytabs-db-url`
- WIF pool: `github-pool`, provider: `github`
- Terraform state bucket: `babytabs-tf-state`

WIF trust is scoped to `waldemarsson/babytabs` on `main` only — no service-account keys are
ever created or committed; CI/CD authenticate via short-lived OIDC-exchanged tokens.

## 3. Local development

`docker-compose.yml` at repo root brings up:
- `postgres` — local Postgres, matching prod major version.
- `app` — the same single-container image (or a dev-mode equivalent), with
  `ConnectionStrings__Default` pointed at the compose Postgres service.

One command: `docker compose up` → `curl localhost:<port>/api/v1/health/ready` returns `200` (default
ASP.NET Core health-check response), and the backend can reach the compose Postgres.
`.devcontainer/` remains
the editor/codespace entry point and is untouched by this work; it may optionally shell out to
compose for a full-stack dev loop.

## 4. CI → CD flow

**CI (`ci.yml`, on `pull_request` and `push: branches: [main]`)** — no cloud auth, fast/free:
1. Setup .NET + Node.
2. Backend: `dotnet build` + `dotnet test`.
3. Frontend: `npm ci`, then `lint`, `format:check`, `check` (svelte-check), `test` (Vitest unit
   suite), and `build`.
4. Terraform: `fmt -check` + `validate` for `infra/bootstrap/` and `infra/`.

**CD (`deploy.yml`, triggered by `workflow_run` when `ci.yml` succeeds on `main`)**:
1. Check out the exact commit CI validated (`workflow_run.head_sha`, never the current `main` tip).
2. `google-github-actions/auth` via WIF (`id-token: write`, no keys).
3. Build the single Dockerfile image.
4. Push to Artifact Registry `babytabs`, tagged with the commit SHA and `latest`.
5. `gcloud run deploy babytabs --image <sha-tag>` — swaps the running revision's image only; Cloud Run service config (env vars, secrets, scaling) remains Terraform-owned and is applied separately.
6. `scripts/smoke.sh "https://$APP_DOMAIN"` — curls `/api/v1/health/ready` with up to 10 retries at 5-second intervals; fails the job (non-zero, no suppression) if the endpoint never returns HTTP 200. Targets the production custom domain, not the Cloud Run `*.run.app` URL.

```
PR / push to main ──> ci.yml (build+test+tf validate, no cloud auth)
CI passes on main ──> deploy.yml (workflow_run)
   checkout validated commit → auth (WIF)
   → build image → push (Artifact Registry, SHA + latest tags)
   → gcloud run deploy (image swap, no terraform)
   → scripts/smoke.sh (curl /api/v1/health/ready, ≤10 retries, fail job if no 200)
```

## 5. Cost note — Neon

Cloud Run scales to zero (`min_instances = 0`) and costs ~$0 when idle. The database now runs
in Neon (outside GCP runtime Terraform) and Cloud Run connects over the network using the
Secret-Manager-provided `ConnectionStrings__Default` URI. Neon has its own free/scale-to-zero
tier, so the runtime stack no longer carries a Cloud SQL standing-cost component.

## 6. Stable contracts (recap)

- Health checks (versioned, split by concern):
  - `GET /api/v1/health/live` → `200` liveness (process up).
  - `GET /api/v1/health/ready` → `200` readiness (DB reachable). Used by the deploy smoke check.
  - Both use the ASP.NET Core `MapHealthChecks` default response (plain-text status, e.g. `Healthy`).
- Auth endpoints (all under `/api/v1/auth/*`):
  - `GET /auth/antiforgery` — issues a CSRF request token (sets the HttpOnly antiforgery cookie; returns `{ token }` for the SPA to echo in `X-CSRF-TOKEN`).
  - `POST /auth/request-code` — emails a six-digit login code to the given address (creates the account on first use) and returns an empty body. **The response never carries the code, in any environment** — it reaches the user only through their mailbox. **Only the newest unconsumed code per email is valid**: requesting again silently deletes any prior unconsumed code for that address. A failed send returns `502` rather than a cheerful success, so a user is never left waiting for mail that will never arrive. Two independent limits, both answering `429`: per client IP (`RateLimit:LoginCodeRequest`, 5/60s), and per recipient address (`RateLimit:LoginCodeAddress`, 5/15min) so no one mailbox can be flooded by an attacker spreading requests across many source IPs. The address limit is enforced inside the endpoint rather than as a rate-limiting policy, because the address lives in the request body; it is counted whether or not the account exists, so it leaks nothing about which addresses are registered.
  - `POST /auth/verify` — exchanges `{ email, code }` for a signed-in session (sets the auth cookie); returns the same `MeResponse` as `GET /auth/me`. The email is required alongside the code because six digits are not unique across accounts. Every failure — unknown address, wrong code, expired, replayed, attempts exhausted — returns an identical `401`, so the endpoint reveals nothing about which addresses have accounts. Guarded by two independent brute-force controls: five failed attempts retire a code outright (`LoginCode:MaxAttempts`), and the endpoint is rate-limited per IP (`RateLimit:LoginCodeVerify`, 10/60s).
  - Codes are emailed rather than linked because BabyTabs is an installed PWA: on iOS a home-screen web app has its own storage container, so tapping a link in a mail client signs in *that* browser and leaves the installed app logged out. A typed code lands the session in whatever context the user started from. See `docs/runbook-resend-sending-domain.md` for the sending setup.
  - `POST /auth/logout` — ends the current session. Requires CSRF token (`X-CSRF-TOKEN` header).
  - `GET /auth/me` — returns `{ id, email, name, language, household }` for the current session (`name` is `null` until the user completes onboarding; `household` is `{ id, memberCount, babyCount }` or `null` pre-household). `401` when no session.
  - `PATCH /auth/me` — sets the authenticated user's display name and language together (`{ name, language }`, both required every call — this is a whole-profile replace, not the partial-update convention below). Trims `name`; rejects empty/whitespace-only. `language` must be one of the codes in the config-bound `SupportedLanguages` section (`BabyTabs.Api.Options.SupportedLanguagesOptions`, default `["en"]` in `appsettings.json` — keep in sync with the frontend's registered locales in `frontend/src/lib/i18n/state.svelte.ts`). Requires CSRF token. Returns updated `MeResponse`.
- Household endpoints (all under `/api/v1/households/*`, require auth + CSRF where mutating):
  - `POST /households` — creates a new household for the current user; `409` if the user already belongs to one. Returns `HouseholdResponse` (id, inviteCode, members, babies, preferences).
  - `GET /households/current` — returns the current user's household snapshot (`HouseholdResponse`); `404` if none. `MemberResponse` includes `joinedAt`.
  - `PUT /households/current/preferences` — replaces the household's tracking preferences wholesale (`{ trackSleep, trackFeed, trackDiaper, trackVitaminD, vitaminDWarningEnabled, vitaminDWarningHour }`, all six required — whole-object replace, so two caregivers editing at once resolve to last-write-wins). `vitaminDWarningHour` is a Stockholm clock hour, `422` outside `0..23`; `404` if the caller has no household. Open to **every member, not just admins** — unlike invite rotation or member removal this configures the shared home screen, not the household's structure. Returns the full updated `HouseholdResponse`.
  - `POST /households/invite` — rotates the invite code (admin-only); returns `{ inviteCode }`. Invite codes have the form `XXXX-XXXX` (8 alphanumeric characters, hyphen-separated).
  - `POST /households/join` — joins a household by invite code (`{ code }`); `409` if already a member, `404` if code unknown. TOCTOU-safe (serialized under a DB-level unique constraint). Returns `HouseholdResponse`.
  - `POST /households/leave` — the current user leaves their household; `409` if they're the sole member (must delete instead). If the leaver was admin and others remain, the remaining member with the earliest `joinedAt` is auto-promoted to admin atomically with the leave — a household always has exactly one admin whenever it has ≥1 member.
  - `DELETE /households/members/{userId}` — admin-only removal of another member; `403` if the caller isn't admin, `409` if `userId` is the caller's own (use leave instead). Removing a member only revokes membership — their previously-logged events are kept.
  - `DELETE /households` — deletes the household and cascades its babies + membership; only succeeds when the caller is admin **and** the sole remaining member (`403`/`409` otherwise).
- Baby endpoints (all under `/api/v1/babies/*`, require auth + CSRF where mutating):
  - `POST /babies` — adds a baby to the current user's household (`{ name, birthDate, avatarColor }`). Returns `BabyResponse` (id, name, birthDate, avatarColor).
  - `GET /babies/{babyId}` — returns `BabyResponse` for a baby the current user can access; `403` if the baby belongs to a different household.
  - `PATCH /babies/{babyId}` — updates name/birthDate/avatarColor (`{ name, birthDate, avatarColor }`, all three required — whole-object replace, not the partial-update convention below); same membership check as `GET`. Returns updated `BabyResponse`.
  - `DELETE /babies/{babyId}` — removes a baby; same membership check as `GET`.
- `GET /babies/{babyId}/feeds/breast/history?endDate=YYYY-MM-DD&days=7|30|90` — returns an oldest-first, zero-filled daily breastfeeding history for the inclusive trailing range ending on the requested Stockholm date. Each `{ date, totalMinutes }` row totals completed breastfeed segments for sessions that started on that date; a session crossing midnight remains wholly attributed to its start date. Both query parameters are required; invalid query values return `422`.
- **Tracking preferences are presentation, never authorization:** the six `HouseholdPreferences` flags decide what the client's home screen offers — which status tiles and daily-summary rows render, and whether/when an unlogged vitamin D dose warns. They are carried on `HouseholdResponse` rather than served from their own endpoint so the home screen gets them on a request it already makes (`requireOnboardedBaby()` awaits `getCurrentHousehold()` on every load). **Event-write endpoints deliberately ignore them** — `POST /babies/{babyId}/sleep|bottle|breast|diaper|vitamin-d` keep succeeding for a type whose toggle is off, so a stale client, a deep link, or a caregiver already mid-flow never meets a new rejection. Adding an enforcement check would be a behavior change, not a hardening; `VitaminDEndpointsTests.PostVitaminD_Should_StillSucceed_WhenTheHouseholdHasVitaminDTrackingOff` guards this. Toggling a type off deletes nothing — its past events stay on the timeline and return in full when it is toggled back on. The columns carry database-level defaults (track everything, warn at 14:00), which is what migrates pre-existing households without a backfill.
- **JSON enum serialization:** all enum-typed fields in API responses and requests serialize as **camelCase strings** (e.g. `AvatarColor.Sage` → `"sage"`). This is a global convention — apply it to any new enum added to the API surface.
- **Calendar days are `Europe/Stockholm`, resolved server-side:** instants stay UTC in storage and on the wire (`DateTimeOffset`, ISO-8601), but *which calendar day* an instant belongs to is always the Stockholm day — never the UTC day, never the device's. One constant owns this per side: `BabyTabs.Domain.Common.AppTimeZone` and `frontend/src/lib/app-timezone.ts`; the IANA id appears nowhere else in code. A Stockholm day is 23, 24 or 25 hours long, so day ranges are half-open (`>= start && < end`) with both bounds converted independently — never `start.AddDays(1)`. The zone must resolve at boot (`AppTimeZone.EnsureAvailable()` in `Program.cs`): missing tzdata is a startup failure, not a silent UTC fallback. The date crosses the wire as `YYYY-MM-DD` on `GET /babies/{babyId}/events?date=` and the optional `GET /babies/{babyId}/today?date=`; a client rendering both passes the *same* date to each, so a day-scoped summary figure and the timeline beneath it cannot describe different days when the two clocks disagree. Deliberately single-zone — the household is in Sweden and there is no per-user timezone setting.
- **PATCH partial-update semantics** (first established by `PATCH /api/v1/events/{eventId}`): every request field is optional; `null` or omitted means "leave unchanged". `notes` is the one exception where an explicit empty string `""` clears the field (there is no separate "was this field provided" tracking — keeps DTOs as plain records). Apply this same convention to any future PATCH endpoint in this codebase — except `PATCH /auth/me` and `PATCH /babies/{babyId}` (see above), which require every field on every call, mirroring their POST/create counterparts.
- **Breastfeed timing is edited through segments, never directly:** a breastfeed session's duration and left/right split are computed purely from `BreastFeedData.Segments`, so the event's own `StartTime`/`EndTime` are a window *around* those segments rather than an independent source of truth. `PATCH /api/v1/events/{eventId}` therefore takes a `segments` array that replaces the list wholesale and re-derives both boundaries from the first and last segment; `startTime`/`endTime` stay rejected for every feed, which is what stops the window and the segments it spans from being moved into disagreement. Legal only for a **completed breastfeed** — a bottle feed, an active session, and every non-feed type reject `segments`. A replacement list must be non-empty (delete the event instead), at most 20 entries, all sides `left`/`right`, all segments closed, each `endedAt >= startedAt`, strictly ordered and non-overlapping, and every timestamp within `[baby.BirthDate, today]` in Stockholm days. Gaps between consecutive segments are pauses and stay legal — they sit inside the window but outside the totals, since totals only ever sum segments. The frontend mirrors every rule it can evaluate in `frontend/src/lib/breastfeed-segments.ts` to block a bad save without a round trip, **in the same order**, so a list breaking several reports the same error on both sides. Two rules are backend-only: the side check (the client offers a two-value toggle, not free text) and the date range (the client doesn't know the baby's birth date) — which is why the date range is validated *last*, after every mirrored rule, so it can only ever fire on a list the client already considered valid. The service stays authoritative.
- Routing: all API routes are versioned under `/api/v1/*`; the SPA fallback guards on the `/api`
  prefix, so any unmatched `/api/*` route 404s and all other paths serve `index.html`.
- Container listens on `$PORT` (Cloud Run injects `8080`).
- Backend DB config key: `ConnectionStrings__Default` (Secret Manager in prod, compose env
  locally).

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
- *Cache-first* for all app-shell assets (HTML, JS, CSS discovered from `/` and `/index.html`
  at install time via `Promise.allSettled` — individual asset failures don't abort the install).
- *Network-only* for every request matching `/api/**` — cached API responses would serve stale
  data, which is worse than a network error.
- *Navigation fallback* to `/` for offline document navigations (SPA routing).

**⚠ Deploy requirement — bump `CACHE_NAME` on every deploy:** `sw.js` uses the constant
`CACHE_NAME = 'babytabs-shell-v1'`. Old caches are deleted on `activate` only when the name
differs from the current install. If `CACHE_NAME` is not changed between deploys, users with an
active SW will continue serving stale shell assets from the previous deploy. Increment the
version suffix (`-v1`, `-v2`, …) in `sw.js` for every production deployment. A TODO in `sw.js`
tracks automating this in CI/CD.

**Icon regeneration (`sips` — macOS only):** the icon set (`icon-192.png`, `icon-512.png`,
`icon-512-maskable.png` in `frontend/static/icons/`) was generated from `frontend/static/icon.png`
using the macOS-built-in `sips` tool. `sips` is not available on Linux/CI. To regenerate icons
on a non-macOS machine use any equivalent tool (e.g. `sharp`, ImageMagick `convert`, or Squoosh)
to resize `icon.png` to 192×192 and 512×512; use the 512×512 output for both the `any` and
`maskable` icon entries in `manifest.json`.
