---
slug: page-load-perf
waypoint: review
status: approved
updated: 2026-07-07
---

# Review: Fix sluggish page loads (~1s)

**Strengths:** All four planned items are implemented correctly and match the plan's
file-by-file spec exactly — every `.AsNoTracking()` addition targets a genuinely read-only
entity that is never later mutated via `db.Entry(...)` (verified by tracing all `db.Entry()`
call sites), the timing middleware is ordered outside `UseExceptionHandler()` so it correctly
observes the final post-exception-handling status code, and `guard.ts`'s `Promise.all` preserves
identical branch outcomes for every case. `dotnet build`, `dotnet test` (203/203),
`npm run check`, `npm run lint`, and `npm run format:check` all pass clean.

## HIGH

- **H1** · `frontend/src/lib/auth.ts:38-60` · `getAntiforgeryToken()` caches the token
  indefinitely but `invalidateAntiforgeryToken()` is exported and never called — grep across
  every mutation call site (`events.ts`, `sleep.ts`, `bottles.ts`, `diapers.ts`, `breastfeed.ts`,
  `households.ts`, `babies.ts`, `auth.ts:108,120`) confirms none of them check for a 400 or
  retry → this is a direct deviation from the plan's own auth.ts bullet: *"Add
  `invalidateAntiforgeryToken()` … called by mutation call sites on a 400 antiforgery-validation
  failure, so a stale/rotated token self-heals with one retry rather than requiring a page
  reload."* Before this change, every mutation fetched a fresh token immediately before use, so
  any token/key rotation self-healed on the very next call; now a rotated token gets cached for
  the whole SPA session and every subsequent write silently 400s until a manual page reload.
  `AntiforgeryEndpointFilter.cs:20-24` already returns a distinguishable "Antiforgery token
  validation failed." detail specifically so a client could detect and retry — that detection
  was never wired up. Concrete production trigger: `infra/cloud_run.tf` sets
  `min_instance_count = 0` (scale-to-zero) and there's no Data Protection key-ring persistence
  package (Redis/GCS), so a cold start after idle scale-to-zero is a realistic way to invalidate
  a cached token. Fix: implement the retry-once-on-400 wiring the plan specifies, ideally
  centralized in one shared fetch helper rather than duplicated across 8 call sites.

## MEDIUM

- **M1** · `backend/BabyTabs.Api/Program.cs:32-43` · the timing middleware has no
  `try/finally` around `await next(context)` → if an exception ever escapes
  `UseExceptionHandler()` unhandled (e.g. `GlobalExceptionHandler.cs`'s `TryWriteAsync` returns
  `false` because the response already started streaming, causing the original exception to
  rethrow past the handler), the request's timing/status line is silently never logged — exactly
  the failure case this middleware was added to give visibility into. Fix: wrap in
  `try/finally` (or `try/catch`-log-rethrow) so the log line is always emitted regardless of how
  the pipeline exits.

## LOW

- **L1** · `frontend/src/lib/guard.ts:21` · `Promise.all([getMe(), getCurrentHousehold()])`
  now always fires `getCurrentHousehold()` (which `.RequireAuthorization()`s) even for
  signed-out/mid-onboarding users where the old sequential code never made that call → end
  behavior is unchanged (the 401→reject is absorbed by the same catch-all `goto('/login')`), and
  this is explicitly what the plan asked for, but it's worth a one-line comment noting the guard
  now implicitly relies on `getCurrentHousehold()` rejecting for unauthenticated users rather
  than an explicit check.
- **L2** · `frontend/src/lib/auth.ts:34-38` · comment says the token is "cached across calls
  within the page's lifetime," but as a module-level variable in this `ssr=false` SPA it
  actually persists across all client-side navigations (until a hard reload) → tighten the
  comment since the real lifetime is directly relevant to reasoning about H1's invalidation gap.
- **L3** · `frontend/src/lib/auth.ts:43-46` · no in-flight de-duplication: two mutations firing
  before the first `getAntiforgeryToken()` fetch resolves will both see
  `cachedAntiforgeryToken === null` and issue duplicate `/auth/antiforgery` requests → harmless
  (both produce valid tokens) but reintroduces, for that narrow race, part of the round-trip
  cost the change was meant to remove. Fix: cache the in-flight `Promise<string>` itself, not
  just the resolved value.

## Spec-compliance checklist

- [x] `guard.ts`: `getMe()` + `getCurrentHousehold()` parallelized via `Promise.all`, branching
      logic unchanged
- [~] `auth.ts`: token caching implemented; `invalidateAntiforgeryToken()` added but **not
      wired to any call site** (see H1) — plan's self-heal requirement unmet
- [x] `EfEventService.cs`: `.AsNoTracking()` on all 5 planned sites
- [x] `EfHouseholdService.cs`: `.AsNoTracking()` on `GetBabyAsync` and all 3
      `GetSnapshotByHouseholdIdAsync` queries; scalar/`AnyAsync` queries correctly left untouched
- [~] `Program.cs`: timing middleware was added, then removed — Cloud Run's built-in request
      logs already cover this in production (see Fix pass note on M1)
- [x] No entity returned from a now-`AsNoTracking()` query is later reused for a
      `db.Entry(...)`-based mutation
- [x] `dotnet test` (203/203), `npm run check`/`lint`/`format:check` all clean
- [ ] No scope creep — confirmed clean aside from the H1 gap (an under-delivery, not creep)

**Verdict: With fixes.** H1 must be addressed (wire the self-heal retry the plan explicitly
commits to) before this ships, given the concrete production trigger from the scale-to-zero
Cloud Run config. M1 and the LOW items are worth fixing but not blocking.

## Fix pass (2026-07-07)

All findings fixed, human requested "fix all":

- **H1 — fixed.** Added `csrfFetch()` in `auth.ts`: attaches the cached token, detects the
  `400`/`"Antiforgery token validation failed."` response via `res.clone().json()`, and on
  detection invalidates the cache and retries once with a fresh token. All 8 mutation call
  sites (`sleep.ts`, `bottles.ts`, `diapers.ts`, `breastfeed.ts`, `households.ts`, `events.ts`,
  `babies.ts`, `auth.ts`'s own `logout`/`updateName`) now route through this one helper instead
  of duplicating the token-fetch-then-fetch pattern.
- **M1 — moot.** Fixed (wrapped in `try/finally`), then the whole timing middleware was removed:
  the user pointed out Cloud Run already emits an automatic `run.googleapis.com/requests` log
  per request with method/path/status/latency, confirmed by a real prod log entry they pasted
  (`GET /api/v1/auth/me` → 401 in 19ms). The custom middleware was pure duplication in
  production, so `Program.cs` no longer has it — see `spec-plan.md` item 4.
- **L1 — fixed.** Added a comment in `guard.ts` documenting that the parallelized guard now
  relies on `getCurrentHousehold()` rejecting on 401 for the signed-out path.
- **L2 — fixed.** Tightened the `auth.ts` comment: the cache is scoped to the SPA session
  (`ssr = false`, survives all client-side navigation until a hard reload), not just "the
  page's lifetime."
- **L3 — fixed.** `cachedAntiforgeryToken` now caches the in-flight `Promise<string>` (with a
  `.catch` that clears the cache on failure so a transient error doesn't poison future calls),
  not just the resolved value — concurrent callers before the first fetch resolves now share one
  request.

Re-verified after fixes: `dotnet build` (0 warnings/errors), `dotnet test` (203/203 passed),
`dotnet format --verify-no-changes` (clean), `npm run check` (0 errors/warnings), `npm run lint`
(clean), `npm run format:check` (clean).
