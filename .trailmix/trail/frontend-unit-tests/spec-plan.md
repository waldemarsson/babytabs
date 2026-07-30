---
slug: frontend-unit-tests
title: Frontend unit test suite (Vitest)
created: 2026-07-30
updated: 2026-07-30
waypoint: spec-plan
status: approved
document: done
tasks: T1:done T2:done T3:done T4:done T5:done
---

# Frontend unit test suite (Vitest) — spec + plan (merged, trivial track)

## Spec

**Problem / why:** The frontend has no test runner. CI gates it with `lint`, `format:check`,
`check`, and `build` — four checks that prove it compiles and is tidy, none that prove it computes
the right answer. The `weight-tracking-fixes` trail is the evidence: its own review accepted an M3
finding as wont-fix because "no browser runtime was available to execute the render/interaction
gates", and the human click-through then found that add-weight and edit-weight could not save at
all. Meanwhile ~1400 lines of `src/lib/*.ts` carry the logic most likely to be silently wrong —
chart axis math, duration/date formatting, view-model assembly, cache invalidation, route-guard
redirects — with no automated coverage at all.

**In scope / out of scope:**
- in: Vitest wired into the existing Vite config; `test` / `test:watch` / `test:coverage` npm
  scripts; a `Run frontend unit tests` step in CI's existing `frontend` job; coverage reporting
  with **no** threshold; and real tests across the logic-bearing modules listed under *Coverage
  target* below.
- out: Svelte component tests (no `vitest-browser-svelte`, no `@testing-library`); E2E /
  Playwright; jsdom or any browser environment; a coverage percentage gate in CI; backend tests
  (`dotnet test` already runs); `.svelte` files of any kind.

**Chosen approach:** Vitest, configured in the existing `frontend/vite.config.ts`, running in the
**node** environment, with tests colocated as `src/lib/<module>.test.ts`.

Vitest over Jest because the project is already on Vite 8 — Vitest reuses that config, its
resolver, and its `$lib` alias for free, where Jest would need a separate transform pipeline for
ESM and SvelteKit's virtual modules. Node environment (not jsdom) because every module in the
coverage target is framework-free: `format.ts` uses only `Intl`/`toLocale*`,
`i18n/state.svelte.ts` already guards `typeof localStorage !== 'undefined'`, and nothing else
touches the DOM. That keeps jsdom out of the dependency tree entirely, and it is the honest
boundary of a unit suite — DOM wiring belongs to a browser-backed layer this trail is not
building.

**Constraints:**
- **Vite 8 compatibility is the one real unknown.** Vite 8 is new; the Vitest release that
  supports it must be verified at install time, not assumed. `npm ls vite` must resolve to a
  single Vite instance — a duplicated Vite is the classic cause of `$lib`/plugin resolution
  failures under Vitest. Resolve in T1 before writing any test; do not paper over it with
  `--force` or a version override without saying so.
- `vite.config.ts` must switch its `defineConfig` import from `vite` to `vitest/config`, or the
  `test` key fails `npm run check`.
- **No Vitest globals.** `describe`/`it`/`expect` are imported explicitly from `vitest` in every
  test file. This keeps `eslint.config.js` and `tsconfig.json` untouched — no globals block, no
  `types: ["vitest/globals"]` — at the cost of one import line per file. Worth it.
- **Time zone must be pinned.** `greeting`, `toDatetimeLocalValue`, `formatClockTime`, and
  `formatBabyAge` all read local time, so an unpinned suite passes on a developer's machine and
  fails on CI's UTC runner. Pin via `test.env.TZ` in the Vitest config. Pin it to a **non-UTC**
  zone (`Europe/Stockholm`) deliberately: `formatBabyAge` carries a comment explaining how it
  reconciles a UTC calendar date against a local-time `now`, and a UTC-pinned suite would never
  exercise that reconciliation — the bug it guards against is invisible at UTC.
- The four existing gates (`lint`, `format:check`, `check`, `build`) must stay green over the new
  test files. Test files live under `src/`, so `svelte-check` and ESLint both see them.
- Terse prose and lean code apply to test files too: no test asserts that a mock was called with
  the arguments it was just handed.

**Coverage target.** "All pure lib modules" means the logic-bearing surface, not every file with
an export. Nine modules are in:

| Module | What gets tested |
|---|---|
| `weight-chart.ts` | `buildChartScale` — the whole AC19/AC20 y-domain rule, x-tick thinning, empty input |
| `format.ts` | every exported formatter — durations, clock/date, baby age, event description/time |
| `today-view-model.ts` | `buildTodayViewModel` — active vs finished feeds, sleep, timeline mapping |
| `auth.ts` | `parseErrorMessage`, antiforgery token caching, `csrfFetch` stale-token retry, `getMe` TTL cache, `needsOnboarding` |
| `households.ts` | `getCurrentHousehold` caching, `404 → null`, `invalidateHouseholdCache` |
| `guard.ts` | the full redirect decision table for both guards |
| `diapers.ts` | `diaperTypeToBooleans` mapping |
| `breastfeed.ts` | `stashStartedSession` / `takeStartedSession` clear-on-read |
| `i18n/state.svelte.ts` | locale get/set, `getLocaleTag`, `getAvailableLocales`, localStorage persistence |

Explicitly **out**, and why: `bottles.ts`, `sleep.ts`, `weights.ts`, `babies.ts`, `events.ts`, and
the HTTP half of `breastfeed.ts` and `auth.ts` are thin `fetch` wrappers with one shape — build
URL, POST JSON, `if (!res.ok) throw new Error(await parseErrorMessage(res))`, return `res.json()`.
A test for those asserts that a stubbed `fetch` returned what the stub was told to return; it
restates the implementation and pins the URL string in a second place. The one piece of
non-obvious behavior they share — `parseErrorMessage` — is tested directly in `auth.ts`, and the
invalidators they call (`invalidateMeCache`, `invalidateHouseholdCache`) are tested directly in
`auth.ts` and `households.ts`. Note what that does *not* cover: that each mutator actually calls
its invalidator. A wrapper that forgot to would not be caught by this suite.
`online.svelte.ts` is out because it is `window`/`navigator` listener wiring, which is exactly what
the node environment excludes. `types.ts` and `index.ts` are types only.

**Acceptance criteria:**
- [ ] AC1: `npm test` in `frontend/` runs the suite once and exits non-zero on failure.
- [ ] AC2: `npm run test:watch` runs it in watch mode for local development.
- [ ] AC3: `npm run test:coverage` produces a coverage report; no threshold is enforced anywhere,
      and coverage does **not** run in CI.
- [ ] AC4: CI's `frontend` job runs `npm test` and a failing test fails the build.
- [ ] AC5: All nine modules in the coverage target have tests covering the behaviors named above,
      including the edge cases listed below.
- [ ] AC6: `npm run lint`, `npm run format:check`, `npm run check`, and `npm run build` all stay
      green with the test files present.
- [ ] AC7: The suite passes with the machine's local time zone set to something other than the
      pinned one — i.e. the pin actually works, verified by running with a different ambient `TZ`.
- [ ] AC8: `npm ls vite` resolves to exactly one Vite version.

**Edge cases** (these are the tests worth writing; the happy paths are the easy half):
- `buildChartScale` with zero weights → empty `points`, so the caller renders the empty state.
- `buildChartScale` with one weight, and with several identical weights → synthesized ±5%/±100 g
  window, never zero-anchored, never the 200–30000 g validation range.
- `buildChartScale` with two near-identical readings → the 200 g minimum span applies.
- `buildChartScale` with all weights on one date → `mapX` returns the horizontal center rather
  than dividing by zero.
- `buildChartScale` with more than 6 unique dates → x-ticks thin to ≤6 and still include first and
  last.
- `formatDuration` at exactly 0, exactly 60 min, and negative input (clamped to 0).
- `formatBabyAge` on the birth date itself (`Newborn`), and at the day/week/month boundaries.
- `formatEventTime` for a bottle and a diaper → bare start time, **not** a zero-length range,
  because the backend stores `EndTime == StartTime` for those kinds.
- `formatEventTime` for a running sleep/breastfeed → the ongoing shape.
- `buildTodayViewModel` with an active breastfeed → `lastFeed` is null and `activeBreastfeed` is
  populated, not both.
- `buildTodayViewModel` with an active sleep → `lastSleep` is null.
- `buildTodayViewModel` with `loggedByName` null or empty → initial falls back to `?`.
- `parseErrorMessage` for an `errors` body, a `title` body, and a non-JSON body (generic
  fallback).
- `csrfFetch` when the first response is the antiforgery `400` → invalidates, refetches, retries
  exactly once; and when it is an ordinary `400` → no retry.
- `getAntiforgeryToken` when the fetch rejects → the cache is cleared, so the next call retries
  instead of replaying the rejected promise.
- `getMe` inside and outside the 60 s TTL, and after `invalidateMeCache()`.
- `getCurrentHousehold` on a `404` → `null`, not a throw.
- Both guards on each branch: no session → `/login`; `name === null` → `/onboarding`; no household
  → `/onboarding/household`; `babyCount === 0` → `/onboarding/baby` (`requireOnboardedBaby` only);
  a thrown fetch → `/login`.
- `requireOnboardedBaby` returns the **last** baby in `household.babies`, and `null` on an empty
  array.

## Plan

**Architecture:** No production code changes. One config block, three npm scripts, one CI step,
and nine colocated test files.

### File structure
- `frontend/vite.config.ts` — Modify — import `defineConfig` from `vitest/config`; add a `test`
  block (`environment: 'node'`, `include: ['src/**/*.test.ts']`, `env: { TZ: 'Europe/Stockholm' }`,
  v8 coverage provider).
- `frontend/package.json` — Modify — add `test`, `test:watch`, `test:coverage` scripts and the
  `vitest` + `@vitest/coverage-v8` devDependencies.
- `.gitignore` (wherever `build/` is already ignored) — Modify — ignore `coverage/`.
- `frontend/eslint.config.js` — Modify — add `coverage/` to the `ignores` array.
- `.github/workflows/ci.yml` — Modify — add `Run frontend unit tests` to the `frontend` job.
- `frontend/src/lib/weight-chart.test.ts` — Create
- `frontend/src/lib/format.test.ts` — Create
- `frontend/src/lib/today-view-model.test.ts` — Create
- `frontend/src/lib/auth.test.ts` — Create
- `frontend/src/lib/households.test.ts` — Create
- `frontend/src/lib/guard.test.ts` — Create
- `frontend/src/lib/diapers.test.ts` — Create
- `frontend/src/lib/breastfeed.test.ts` — Create
- `frontend/src/lib/i18n/state.test.ts` — Create

### Tasks

#### T1: Runner wiring
**Files:** Modify — `frontend/vite.config.ts`, `frontend/package.json`,
`frontend/eslint.config.js`, `.gitignore`
**Deliverable:** `npm test`, `npm run test:watch`, and `npm run test:coverage` all work against a
single throwaway test, on a single Vite instance.
**Behaviors to cover with tests:** One temporary smoke test proving the runner resolves `$lib`
imports and compiles a `.svelte.ts` rune module (import `t()` from `$lib/i18n/state.svelte` and
assert it returns a dictionary). Delete it once T3 lands real `format.ts` coverage that proves the
same thing.
**Gate:** `npm ls vite` shows one version (AC8); `npm test` passes; `npm run check`, `npm run
lint`, `npm run format:check`, `npm run build` stay green (AC6). If Vitest and Vite 8 cannot be
reconciled, **stop and report** rather than pinning Vite backwards — that would change the
production build for the sake of the test suite.

#### T2: Chart and view-model math
**Files:** Create — `weight-chart.test.ts`, `today-view-model.test.ts`
**Deliverable:** The two pure transforms are covered, edge cases first.
**Behaviors to cover with tests:** Every `buildChartScale` and `buildTodayViewModel` bullet in
*Edge cases*, plus a happy path each. `buildChartScale` assertions should target the domain rules
(never zero-anchored, minimum span honored, tick count) rather than exact pixel values, so
harmless refactors of the interpolation don't churn the suite.
**Gate:** `npm test` passes.

#### T3: Formatting and i18n
**Files:** Create — `format.test.ts`, `i18n/state.test.ts`
**Deliverable:** Every exported formatter covered, with time zone pinned and verified.
**Behaviors to cover with tests:** The `formatDuration` / `formatBabyAge` / `formatEventTime`
bullets in *Edge cases*; `formatEventDescription` for all four `kind` values; `sortedBreastSides`
ordering including the equal-minutes tie; `formatTimer` zero-padding; `greeting` at the 12:00 and
18:00 boundaries. For i18n: `getLocale` default, `setLocale` round-trip, `getLocaleTag` mapping,
and localStorage persistence with a stubbed `localStorage`. Use `vi.setSystemTime` for anything
reading "now".
**Gate:** `npm test` passes, and passes again under a different ambient `TZ` (AC7) — e.g.
`TZ=Pacific/Auckland npm test`.

#### T4: Fetch-layer logic — caching, CSRF retry, guards
**Files:** Create — `auth.test.ts`, `households.test.ts`, `guard.test.ts`, `diapers.test.ts`,
`breastfeed.test.ts`
**Deliverable:** The stateful, non-obvious half of the fetch layer is covered.
**Behaviors to cover with tests:** The `parseErrorMessage`, `csrfFetch`, `getAntiforgeryToken`,
`getMe`, and `getCurrentHousehold` bullets in *Edge cases*, with `fetch` stubbed via
`vi.stubGlobal` and the clock via `vi.useFakeTimers`. Guards need `vi.mock('$app/navigation')` and
`vi.mock('$app/paths')`; assert on the resolved path each branch redirects to. Module-level caches
(`cachedMe`, `cachedHousehold`, `cachedAntiforgeryToken`, `startedSession`) survive between tests
in the same file — reset them in `beforeEach` via the exported invalidators, or
`vi.resetModules()` where no invalidator exists, or the suite passes in isolation and fails in
sequence.
**Gate:** `npm test` passes, and passes with `--sequence.shuffle` — proving no test depends on
another's leftover cache state.

#### T5: CI
**Files:** Modify — `.github/workflows/ci.yml`
**Deliverable:** The `frontend` job runs the suite.
**Behaviors to cover with tests:** n/a — verified by the gate.
**Gate:** `Run frontend unit tests` (`npm test`, `working-directory: frontend`) sits after
`Type-check frontend` and before `Build frontend`, so a logic failure reports before the slower
build runs. Coverage is deliberately **not** a CI step (AC3). Confirm by pushing the branch and
watching the job, or by re-reading the workflow diff if no push is wanted yet.

### Tests
- AC1, AC2 → T1 / scripts run the suite once and in watch mode
- AC3 → T1 / coverage script exists, CI has no coverage step
- AC4 → T5 / CI step present and gating
- AC5 → T2, T3, T4 / all nine modules
- AC6 → T1 / four existing gates green
- AC7 → T3 / suite passes under a foreign ambient `TZ`
- AC8 → T1 / single Vite instance

## Open questions
- None. Test scope (all logic-bearing lib modules), coverage (report, no threshold), and track
  (collapsed spec-plan) were settled before this artifact was written.
