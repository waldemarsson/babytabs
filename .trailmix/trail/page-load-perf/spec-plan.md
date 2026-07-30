---
slug: page-load-perf
title: Fix sluggish page loads (~1s)
created: 2026-07-07
updated: 2026-07-07
waypoint: spec-plan
status: approved
document: skipped
---

# Spec + Plan: Fix sluggish page loads (~1s)

**Goal:** cut perceived page-load latency on Today and the log pages, and add just enough
logging to see request timing going forward.

**Collapsed Discuss+Plan** — trivial-to-moderate, low design ambiguity, root causes already
confirmed by codebase investigation. Full trail not warranted.

## Root cause analysis

Two independent contributors, investigated separately:

**Frontend (dominant suspect — matches "up to a second", every page affected):**
Every gated page (`/`, `/log/sleep`, `/log/feed`, `/log/feed/breastfeed`) runs
`requireOnboardedBaby()` (`frontend/src/lib/guard.ts:16`), which does 3 **strictly sequential**
HTTP round trips before anything renders (`ssr = false` app-wide, `+layout.ts:3`):
`getMe()` → `getCurrentHousehold()` → `getToday()`+`getEvents()` (already parallel). Each round
trip pays full request/response latency; on a real network (not localhost) 2 sequential trips
easily cost several hundred ms before the page even starts its data fetch.

On top of that, **every mutation** (log sleep/bottle/diaper/breastfeed, edit/delete, switch
side, etc.) fetches a fresh antiforgery token first (`getAntiforgeryToken()`,
`frontend/src/lib/auth.ts:35`) — one extra full round trip before the real request, on every
single write action in the app.

**Backend (secondary — real but smaller at current data volumes):**
`GetTodayAsync` (`backend/BabyTabs.Infrastructure/Events/EfEventService.cs:22-55`) does 7
sequential DB queries on one `DbContext` (not thread-safe, so can't trivially `Task.WhenAll`).
Indexes are fine (`BabyId+Type+StartTime` composite exists and matches these queries). No
`.AsNoTracking()` anywhere — every read pays for change-tracking overhead it never uses.
No request-timing logging exists at all today, so there's no way to confirm which layer is
actually slow in production.

## Scope for this pass

**In scope (high win, low risk):**
1. Parallelize `getMe()` + `getCurrentHousehold()` in `guard.ts` (they don't depend on each
   other's data, only on the routing decision made after both resolve) — 3 sequential round
   trips → 2.
2. Cache the antiforgery token client-side after first fetch; refetch only if unset or a
   mutation gets a 400 back — removes 1 round trip from every single write action.
3. Add `.AsNoTracking()` to every pure-read query in `EfEventService` and
   `EfHouseholdService` (the "last event", diaper-count, breastfeed-lookback, auth-check, and
   household-snapshot queries) — mechanical, zero behavior change (none of these entities are
   mutated), real CPU/allocation win under load.
4. ~~Add lightweight per-request timing middleware~~ — **implemented then removed.** Cloud
   Run already emits an automatic `run.googleapis.com/requests` log per request (method, path,
   status, `httpRequest.latency`) with no app code involved — confirmed by the user pasting a
   real prod log entry (`GET /api/v1/auth/me` → 401 in 19ms). A custom middleware doing the
   same thing in `Program.cs` was pure duplication in every environment that matters
   (production); not worth keeping for local-only dev visibility. Use the existing Cloud Run
   request logs (filter by `logName="…/requests"`, sort by `httpRequest.latency`) to see which
   endpoint is actually slow instead.

**Explicitly deferred (flagged, not implemented — smaller win or bigger risk than the above):**
- Collapsing `GetTodayAsync`'s 3 "last event by type" queries into 1: real fix would need
  either Postgres `DISTINCT ON` raw SQL (no raw-SQL precedent anywhere in this codebase today)
  or an `IDbContextFactory`-based parallel-fetch refactor (bigger DI/constructor change). Given
  the frontend waterfall is the much larger contributor to "up to a second," not bundling this
  in — worth a follow-up if Cloud Run's request logs (`httpRequest.latency` on
  `/babies/{id}/today`) show it matters in practice.
- The per-mutation "resolve logged-by name" extra query (`ResolveLoggedByNameAsync`,
  `EfEventService.cs:706`): the auth cookie only carries `ClaimTypes.NameIdentifier`, not the
  name (confirmed in `AuthEndpoints.cs:87`), so removing this round trip would mean adding the
  name to the auth claims (re-issue-on-rename complexity) — out of scope here.
- `GetSnapshotByHouseholdIdAsync`'s 3 sequential queries (`EfHouseholdService.cs:192`) — same
  category as above, smaller win.
- Full OpenTelemetry adoption: `.github/instructions/references/dotnet-backend/03-resilience-observability.md`
  recommends OTel traces/metrics/logs as the documented best practice for observability. That's
  a real conflict with doing "just" a Stopwatch+ILogger middleware — flagging per the backend
  instructions' conflict-callout rule. Decision: OTel is a much bigger undertaking (new
  dependency, exporter config, infra work) than this perf-fix pass warrants; the lightweight
  middleware is proposed as a pragmatic interim step, not a replacement.

## File-by-file plan

- `frontend/src/lib/guard.ts` — `requireOnboardedBaby()`: fire `getMe()` and
  `getCurrentHousehold()` concurrently via `Promise.all`, then run the existing sequential
  branching logic (needsOnboarding → household → babies) against the resolved values.
- `frontend/src/lib/auth.ts` — `getAntiforgeryToken()`: module-level cached token variable;
  return cached value if present, otherwise fetch and cache. Add `invalidateAntiforgeryToken()`
  (or inline reset) called by mutation call sites on a 400 antiforgery-validation failure, so a
  stale/rotated token self-heals with one retry rather than requiring a page reload.
- `backend/BabyTabs.Infrastructure/Events/EfEventService.cs` — add `.AsNoTracking()` to:
  `GetTodayAsync`'s 3 last-event queries, `GetEventsForDateAsync`'s join query,
  `ComputeDiaperCountsAsync`, `GetLastCompletedBreastDataAsync`, `ResolveAuthorizedBabyAsync`
  (both the baby lookup and the membership `AnyAsync` — note `AnyAsync` doesn't track anyway,
  but the `Babies.SingleOrDefaultAsync` does).
- `backend/BabyTabs.Infrastructure/Households/EfHouseholdService.cs` — add `.AsNoTracking()` to
  `GetBabyAsync`'s baby lookup, `GetSnapshotByHouseholdIdAsync`'s 3 queries, and any other
  pure-read lookups (`UserHasHouseholdAsync`, `GetHouseholdIdForUserAsync` are `AnyAsync`/
  scalar-projection already, no entity tracking to strip).
- `backend/BabyTabs.Api/Program.cs` — a request-timing middleware was added here and then
  removed once the user confirmed Cloud Run's built-in `run.googleapis.com/requests` log
  already covers per-request method/path/status/latency — no code change needed for item 4 in
  the end; use Cloud Logging directly instead.

## Verification
- Backend: `dotnet test` (existing integration tests must still pass — `.AsNoTracking()` must
  not break any test that relies on tracked-entity mutation elsewhere; mutation paths in
  `EditEventAsync`/`StopSleepAsync`/etc. are untouched, only read-only queries change).
- Frontend: `npm run check` + existing test suite; manually exercise the Today page and one log
  flow (e.g. log a diaper) in the browser to confirm no functional regression and to eyeball
  the reduced wait.
- Backend/frontend perceived latency: check Cloud Run's request logs
  (`logName="projects/<project>/logs/run.googleapis.com%2Frequests"`) sorted by
  `httpRequest.latency` for `/api/v1/*` paths to see actual production timing.
