---
slug: r11-mvp-acceptance
waypoint: plan
status: approved
updated: 2026-07-06
---

# Plan: R11 — Remove mock module + full MVP acceptance pass

**Goal:** delete `frontend/src/lib/mock/` with zero behavior loss, and prove the app meets
`mvp.md` §20 end-to-end against real Postgres data.

**Architecture:** Peel the three still-live pieces of the mock module off into real homes —
shared types → `$lib/types.ts`, the onboarding/active-baby guard → one shared `$lib/guard.ts`
helper used by all 4 gated pages, and Today's reactive view-model → a local `$state` built by a
pure `today-view-model.ts` transform — then delete the directory and run the full verification
pass. (Everything else `mock/state.svelte.ts` still exports — `createHousehold`, `joinHousehold`,
`addBaby`, `logDiaper`, `logBottle`, `startBreastfeed`, `switchBreastfeedSide`, `finishBreastfeed`,
`undoLastEvent`, `getCurrentUserInitial`, plus the `Baby`/`Household`/`HouseholdMember`/
`AvatarColor`/`DiaperCounts`/`FinishBreastfeedResult` types — is already dead code: no current
importer references them, per grep. They're deleted with the directory, not migrated.)

## Global constraints
- Keep existing screen UI/UX exactly as built — only the data layer changes.
- No client-side authorization logic beyond the existing onboarding/active-baby guard — server
  already enforces household/baby scoping.
- No `localStorage`-only state may remain anywhere in the app after this task.

## File structure
- `frontend/src/lib/types.ts` — Create — relocated shared types: `DiaperType`, `EventDetail`,
  `FeedDetail`, `TimelineEvent`, `BreastSide` (`'L'|'R'`, Today's display convention — distinct
  from `breastfeed.ts`'s server-facing `'left'|'right'` `BreastSide`, kept as-is),
  `BreastfeedSegment`, `ActiveBreastfeed`. Verbatim shapes, just relocated.
- `frontend/src/lib/guard.ts` — Create — `requireOnboardedBaby()`, lifted from Today page's
  existing inline guard sequence.
- `frontend/src/lib/today-view-model.ts` — Create — `TodayViewModel` type + pure
  `buildTodayViewModel()`, replacing `seedTodayFromServer`'s mapping logic.
- `frontend/src/routes/+page.svelte` — Modify — local `$state` view-model via
  `today-view-model.ts`; guard call switched to `requireOnboardedBaby()`.
- `frontend/src/routes/log/sleep/+page.svelte`, `log/feed/+page.svelte`,
  `log/feed/breastfeed/+page.svelte` — Modify — guard call switched to `requireOnboardedBaby()`.
- `frontend/src/lib/format.ts`, `frontend/src/lib/diapers.ts`,
  `frontend/src/routes/log/diaper/+page.svelte`,
  `frontend/src/routes/log/diaper/[eventId]/+page.svelte` — Modify — type imports switched to
  `$lib/types`.
- `frontend/src/lib/mock/` — Delete — entire directory.
- `docs/r11-acceptance-checklist.md` — Create — manual two-user verification steps + results.
- `docs/backend-roadmap.md` — Modify — R11 status row only.

## Public contracts
- `$lib/types.ts` — `DiaperType`, `EventDetail`, `FeedDetail`, `TimelineEvent`, `BreastSide`,
  `BreastfeedSegment`, `ActiveBreastfeed` — same shapes as the current mock module, relocated
  verbatim; existing consumers change only their import path.
- `$lib/guard.ts` — `requireOnboardedBaby(): Promise<HouseholdBaby | null>` — not logged in →
  redirect `/login`, return `null`; needs onboarding → redirect `/onboarding`, return `null`; no
  household → redirect `/onboarding/household`, return `null`; household with zero babies →
  redirect `/onboarding/baby`, return `null`; otherwise return the last baby in
  `household.babies` (preserves Today's current "most recently added baby" selection) with no
  redirect.
- `frontend/src/lib/today-view-model.ts` — `TodayViewModel` (fields: `lastSleep`, `lastFeed`,
  `lastDiaper`, `suggestedBreastSide`, `diaperCounts`, `events`, `awakeSince`,
  `activeBreastfeed` — same shape the page already renders against) and
  `buildTodayViewModel(today: TodayResponse, events: EventResponse[]): TodayViewModel`.

## Tasks

### T1: Shared types module
**Files:** Create `frontend/src/lib/types.ts`. Modify `frontend/src/lib/format.ts`,
`frontend/src/lib/diapers.ts`, `frontend/src/routes/log/diaper/+page.svelte`,
`frontend/src/routes/log/diaper/[eventId]/+page.svelte`, and any other current importer of these
types found by grep at implementation time.
**Deliverable:** the 7 types listed above live in `$lib/types.ts`; every current importer of them
from `$lib/mock/state.svelte` now imports from `$lib/types` instead.
**Contract:** see Public contracts.
**Behaviors to cover:** pure type relocation, no runtime behavior change — covered by the
TypeScript compiler, not test cases.
**Gate:** `npm run check` green; `rg "from '\$lib/mock'" frontend/src/lib/format.ts
frontend/src/lib/diapers.ts frontend/src/routes/log/diaper` returns nothing.

### T2: Shared onboarding/active-baby guard
**Files:** Create `frontend/src/lib/guard.ts`. Modify `frontend/src/routes/+page.svelte`,
`routes/log/sleep/+page.svelte`, `routes/log/feed/+page.svelte`,
`routes/log/feed/breastfeed/+page.svelte`.
**Deliverable:** all 4 pages call `requireOnboardedBaby()`; mock's `hasCompletedOnboarding()` /
`getActiveBaby()` have no remaining callers.
**Contract:** see Public contracts.
**Behaviors to cover:** logged-out user redirected to `/login`; needs-onboarding user redirected
to `/onboarding`; household with zero babies redirected to `/onboarding/baby`; happy-path user
gets the correct baby back with no redirect — each verified on all 4 gated pages.
**Gate:** `npm run check` / `npm run lint` green; manual pass through the 4 behaviors above on
all 4 routes.

### T3: Today page local view-model
**Files:** Create `frontend/src/lib/today-view-model.ts`. Modify `frontend/src/routes/+page.svelte`.
**Deliverable:** Today renders entirely from page-local `$state`, with no `$lib/mock` import.
`buildTodayViewModel()` replaces `seedTodayFromServer`'s mapping logic one-for-one, *except*: it
drops the "skip seeding when server has zero events but local state has some" guard — that
existed only to protect mock demo data during the R2–R5 mixed mock/real period, which is over;
every write path is real now, so a fresh server response (including a genuinely empty one) is
always authoritative. `awakeSince` and `activeBreastfeed` are carried over unchanged as
currently-inert fields (see Risks) — not fixed in this task.
**Contract:** see Public contracts.
**Behaviors to cover:** zero-event baby renders the empty state correctly; refreshing after
logging an event updates `lastFeed`/`lastDiaper`/`diaperCounts`/`suggestedBreastSide`/`events`
correctly; a thrown fetch error during a refresh leaves the prior on-screen state unchanged
(existing outer try/catch behavior, unaffected by this task).
**Gate:** `npm run check` / `npm run lint` / `npm run format:check` green; manual browser check
of: empty-state baby, post-log-event refresh, and a simulated network failure (devtools
offline toggle) leaving prior state on screen.

### T4: Delete mock module
**Files:** Delete `frontend/src/lib/mock/` (entire directory, including the dead
`createHousehold`/`joinHousehold`/`addBaby`/`logDiaper`/`logBottle`/`startBreastfeed`/
`switchBreastfeedSide`/`finishBreastfeed`/`undoLastEvent`/`getCurrentUserInitial` exports and
their now-unused types).
**Deliverable:** directory gone; zero remaining references to it anywhere in the frontend.
**Contract:** none.
**Behaviors to cover:** none (deletion only) — covered by the grep gate.
**Gate:** `rg "\$lib/mock" frontend/src` and `rg "\bmock\." frontend/src` both empty;
`npm run check` / `lint` / `format:check` green.

### T5: Full test suite + two-user manual acceptance pass
**Files:** Create `docs/r11-acceptance-checklist.md`. Modify `docs/backend-roadmap.md` (R11
status row only).
**Deliverable:** `dotnet test` green across all 5 backend projects (Domain, Domain.Tests,
Infrastructure, Api, Api.IntegrationTests); frontend check/lint/format all green; a two-user
browser session (two accounts sharing one household, with a full page reload or new session
for at least one user) walks every `mvp.md` §20 bullet against real Postgres data, with steps and
results written to the new checklist doc; roadmap R11 row flipped to done.
**Contract:** none — verification task.
**Behaviors to cover:** each of the 10 §20 bullets (last sleep, today's sleep duration, last
feed, bottle-vs-breast, bottle ml today, next breast recommendation, last diaper time, diaper
type, today's timeline, who logged each event), demonstrated against real data post-reload.
**Gate:** `dotnet test`, `npm run check`, `npm run lint`, `npm run format:check` all green;
checklist doc committed; roadmap row updated.

## Tests
- AC1 (zero `$lib/mock` references, directory gone) → T4's grep gate
- AC2 (Today renders correctly off local state) → T3
- AC3 (all 4 pages guard correctly via one shared implementation) → T2
- AC4 (`dotnet test` + npm check/lint/format all green) → T4/T5 gates
- AC5 (two-user live acceptance pass, recorded) → T5
- AC6 (roadmap row updated) → T5

## Risks / trade-offs
- `today.awakeSince` and `today.activeBreastfeed` are already inert in production — no live code
  path has set either since R3–R6 replaced the mock write functions, so the Feed quick-action
  never actually detects a truly active breastfeed session (`handleFeedAction` always navigates
  to `/log/feed`, never `/log/feed/breastfeed`), and the distinct "awake since" hero (separate
  from the active-sleep hero) never renders. This plan preserves that inert behavior byte-for-byte
  rather than fixing it — spec scope is data-layer parity, not new behavior. Flag at plan
  sign-off if this should be fixed as part of T3 instead of a later fast-follow.
- Dropping `seedTodayFromServer`'s empty-events guard (T3) is a literal behavior change from
  today's code, even though it's provably dead weight now — called out explicitly rather than
  silently dropped.
- Switching Today's own guard to `requireOnboardedBaby()` (T2) touches the most-hit route in the
  app; low risk since the helper is a straight lift of Today's existing exact sequence, but worth
  extra manual attention during T2's gate.

## Open questions
- None — confirmed at plan sign-off: T3 preserves current (inert) `awakeSince`/
  `activeBreastfeed` behavior as-is; the detection fix is a fast-follow, not part of R11.
