---
slug: breastfeed-pause
waypoint: plan
status: approved
updated: 2026-07-26
tasks: T1:done T2:done T3:done T4:done T5:done
---

# Plan: Breastfeed pause/resume

**Goal:** Let a caregiver pause and resume an active breastfeed session so interruptions don't
inflate side totals or distort the next-side recommendation.

**Architecture:** A pause is *the absence of an open segment on an unfinished event* — pause closes
the open segment, resume appends a new open segment on the same side, `BabyEvent.EndTime` stays
null throughout. No schema change, no new persisted fields; the pause gap is excluded from totals
for free because `ClosedSegmentMinutes` and `SegmentMinutesIncludingOpen` only ever sum segments.
Two new service methods + two endpoints mirror `SwitchBreastAsync`/`FinishBreastAsync` exactly and
reuse `ResolveActiveBreastEventAsync` for all not-found/forbidden/finished/invalid handling. The
session response gains an explicit `isPaused` flag so no client infers paused state from a null.

## Global constraints
- Follow `.github/instructions/dotnet-backend.instructions.md` and
  `.github/instructions/frontend.instructions.md` and their reference topic files.
- Write endpoints require `AntiforgeryEndpointFilter` and `RequireAuthorization`, matching
  switch/finish.
- All user-facing copy goes through `$lib/i18n` locale files — no literals in components.
- Both Pause and Resume are online-only actions, disabled when `isOnline()` is false, consistent
  with the other session controls.
- Server time is authoritative (`timeProvider.GetUtcNow()`); the client never sends timestamps.

## File structure
- `backend/BabyTabs.Domain/Events/TodaySummary.cs` — Modify — `BreastFeedSummary` gains
  `IsPaused`; doc comment for `CurrentSide` restated (see contracts).
- `backend/BabyTabs.Domain/Events/IEventService.cs` — Modify — declare `PauseBreastAsync` /
  `ResumeBreastAsync`.
- `backend/BabyTabs.Domain/Events/BreastFeedData.cs` — Modify — doc comment only: describe the
  pause gap (no open segment while paused).
- `backend/BabyTabs.Infrastructure/Events/EfEventService.cs` — Modify — implement the two methods
  next to `SwitchBreastAsync`/`FinishBreastAsync`; `MapBreastFeedSummary` derives `IsPaused` and the
  paused side.
- `backend/BabyTabs.Api/Feeds/BreastEndpoints.cs` — Modify — two routes, two handlers,
  `BreastSessionResponse.IsPaused`, updated `ToBreastSessionResponse`.
- `backend/BabyTabs.Api.IntegrationTests/EventServiceTests.cs` — Modify — service-level pause/resume
  and totals behaviors.
- `backend/BabyTabs.Api.IntegrationTests/BreastEndpointsTests.cs` — Modify — endpoint-level
  pause/resume: flow, antiforgery, forbidden/not-found, conflicts.
- `frontend/src/lib/breastfeed.ts` — Modify — `pauseBreastfeed`/`resumeBreastfeed`,
  `BreastSessionResponse.isPaused`.
- `frontend/src/lib/events.ts` — Modify — breastfeed `FeedSummary` variant gains `isPaused`.
- `frontend/src/lib/types.ts` — Modify — redefine `ActiveBreastfeed` for the Today indicator; delete
  the now-unused `BreastfeedSegment` and the `'L' | 'R'` `BreastSide` alias (only referenced by it).
- `frontend/src/lib/today-view-model.ts` — Modify — populate `activeBreastfeed` from
  `today.lastFeed`; update the "deliberately always null" comment to cover only `awakeSince`.
- `frontend/src/routes/log/feed/breastfeed/+page.svelte` — Modify — paused restore, paused card
  state, Pause/Resume row, conflict-refetch.
- `frontend/src/routes/+page.svelte` — Modify — render the active-session indicator.
- `frontend/src/lib/i18n/locales/en.ts` — Modify — pause/resume/paused copy (only locale present).

## Public contracts (keep stable across tasks)

**Backend**
- `BabyTabs.Domain/Events/TodaySummary.cs` — `BreastFeedSummary(Guid? EventId, DateTimeOffset At,
  bool IsActive, int LeftMinutes, int RightMinutes, string? CurrentSide,
  DateTimeOffset? CurrentSideStartedAt, bool IsPaused)` — `IsPaused` appended last.
  `CurrentSide` is now **the side the session is on whenever `IsActive`** — the open segment's side
  while running, the last closed segment's side while paused; still null when not active.
  `CurrentSideStartedAt` is null while paused, which is what freezes the client timer.
- `BabyTabs.Domain/Events/IEventService.cs` —
  `Task<Result<BreastFeedSummary>> PauseBreastAsync(Guid userId, Guid eventId, CancellationToken ct = default)`
  — closes the open segment, leaves `EndTime` null.
- `BabyTabs.Domain/Events/IEventService.cs` —
  `Task<Result<BreastFeedSummary>> ResumeBreastAsync(Guid userId, Guid eventId, CancellationToken ct = default)`
  — appends an open segment on the last segment's side.
- `POST /api/v1/events/{eventId:guid}/feeds/breast/pause` → `200 BreastSessionResponse`
- `POST /api/v1/events/{eventId:guid}/feeds/breast/resume` → `200 BreastSessionResponse`
- `BabyTabs.Api/Feeds/BreastEndpoints.cs` — `BreastSessionResponse(Guid EventId, bool IsActive,
  int LeftMinutes, int RightMinutes, string? CurrentSide, DateTimeOffset? CurrentSideStartedAt,
  bool IsPaused)` — `IsPaused` appended last.
- Conflict messages (new, `ConflictException` → 409): pause with no open segment →
  `"Breastfeed session is already paused."`; resume with an open segment →
  `"Breastfeed session is not paused."`; resume with no segment to read a side from →
  `"Breastfeed session has no segment to resume."`

**Frontend**
- `$lib/breastfeed` — `BreastSessionResponse` gains `isPaused: boolean`.
- `$lib/breastfeed` — `pauseBreastfeed(eventId: string): Promise<BreastSessionResponse>`
- `$lib/breastfeed` — `resumeBreastfeed(eventId: string): Promise<BreastSessionResponse>`
- `$lib/events` — breastfeed `FeedSummary` variant gains `isPaused: boolean`.
- `$lib/types` — `ActiveBreastfeed { currentSide: BreastSideName; currentSideStartedAt: string | null;
  isPaused: boolean }`
- `$lib/i18n` — `log.breastfeed.pause`, `log.breastfeed.resume`, `log.breastfeed.pausedLabel`;
  `today.activeFeed.running(sideLabel, elapsed)`, `today.activeFeed.paused(sideLabel)`.

## Tasks

### T1: Domain contract + pause/resume service methods
**Files:** Modify — `backend/BabyTabs.Domain/Events/TodaySummary.cs`,
`backend/BabyTabs.Domain/Events/IEventService.cs`,
`backend/BabyTabs.Domain/Events/BreastFeedData.cs`,
`backend/BabyTabs.Infrastructure/Events/EfEventService.cs`,
`backend/BabyTabs.Api.IntegrationTests/EventServiceTests.cs`

**Deliverable:** `PauseBreastAsync`/`ResumeBreastAsync` work end to end at the service layer, and
`BreastFeedSummary` reports `IsPaused` plus a non-null `CurrentSide` while paused. Both methods
resolve through `ResolveActiveBreastEventAsync`, stamp `UpdatedAt` from `timeProvider.GetUtcNow()`,
and re-serialise `Data` the same way switch/finish do. `MapBreastFeedSummary` picks the open segment
while running and the last segment while paused.

**Contract:** the four backend items under Public contracts except the two HTTP routes.

**Behaviors to cover with tests:**
- Pause on a running session closes the open segment, leaves `EndTime` null, and the returned
  summary has `IsActive` true, `IsPaused` true, `CurrentSideStartedAt` null, `CurrentSide` = the
  side that was running.
- Resume after a pause appends an open segment on the same side; summary has `IsPaused` false and a
  fresh `CurrentSideStartedAt`.
- Start left → advance 4 min → pause → advance 10 min → resume → advance 1 min → finish: left
  totals 5 minutes, right 0, and the pause gap appears nowhere in the totals.
- Pausing an already-paused session and resuming a running session each return
  `ConflictException`, and the stored segment list is unchanged.
- Finishing from a paused state succeeds, `EndTime` is the finish time, and totals exclude the
  trailing pause.
- Pause immediately after start yields a zero-minute closed segment and a well-formed segment list.
- A session that is started, switched and finished without any pause serialises `Data` identically
  to today's output.

**Gate:** `cd backend && dotnet test` — green.

### T2: Pause/resume endpoints
**Files:** Modify — `backend/BabyTabs.Api/Feeds/BreastEndpoints.cs`,
`backend/BabyTabs.Api.IntegrationTests/BreastEndpointsTests.cs`

**Deliverable:** Both routes registered in `MapBreastEndpoints` with
`AddEndpointFilter<AntiforgeryEndpointFilter>()` inside the `RequireAuthorization()` group, handlers
shaped exactly like `SwitchBreastAsync` (`TryGetUserId` → service → `ToHttpResultAsync`), and
`isPaused` present on every `BreastSessionResponse`.

**Contract:** the two HTTP routes and `BreastSessionResponse.IsPaused`.

**Behaviors to cover with tests:**
- Start → pause → `GET /today` still reports the session active, with `isPaused` true; resume →
  finish returns totals excluding the pause.
- Both routes reject a request without an antiforgery token, matching the existing
  `BreastfeedPostEndpoints_Should_RequireAntiforgeryToken` expectation.
- Both routes return the same status as switch/finish for an event in another household, an unknown
  event id, a soft-deleted event, a non-breast event, and an already-finished event.
- Double pause and resume-while-running each return 409.

**Gate:** `cd backend && dotnet test` — green.

### T3: Frontend API clients and response types
**Files:** Modify — `frontend/src/lib/breastfeed.ts`, `frontend/src/lib/events.ts`

**Deliverable:** `pauseBreastfeed`/`resumeBreastfeed` following the `switchBreastfeedSide` shape
(`csrfFetch`, POST, `{}` body, `parseErrorMessage` on failure), `isPaused` on
`BreastSessionResponse` and on the breastfeed `FeedSummary` variant.

**Contract:** the `$lib/breastfeed` and `$lib/events` items under Public contracts.

**Behaviors to cover with tests:** No test runner exists in `frontend/` and this task adds no
logic — type checking is the verification. Do not add a test framework.

**Gate:** `cd frontend && npm run check && npm run lint` — no errors.

### T4: Breastfeed screen pause/resume
**Files:** Modify — `frontend/src/routes/log/feed/breastfeed/+page.svelte`,
`frontend/src/lib/i18n/locales/en.ts`

**Deliverable:** The active screen shows a full-width Pause button above the `Switch | Finish` row
while running, and a full-width Resume above a Finish-only row while paused (no Switch while
paused). The current-side card shows the running side with the live ticking segment timer, or — when
paused — the paused label and that side's accumulated total as a static duration, so nothing
advances. Session restore no longer requires a non-null `currentSide`/`currentSideStartedAt`: an
`isActive` breastfeed with an `eventId` restores, carrying `isPaused` through. A failed pause/resume
surfaces the error message and refetches the session from `getToday` so a second device's pause
can't leave the screen out of sync. All copy from `t().log.breastfeed`.

**Behaviors to cover with tests:** No frontend test runner — verify by gate plus a manual pass of
AC6/AC8: pause, reload the screen, confirm the paused session restores with a frozen timer and
correct side totals, then resume and finish.

**Gate:** `cd frontend && npm run check && npm run lint && npm run build` — no errors.

### T5: Today active-session indicator
**Files:** Modify — `frontend/src/lib/types.ts`, `frontend/src/lib/today-view-model.ts`,
`frontend/src/routes/+page.svelte`, `frontend/src/lib/i18n/locales/en.ts`

**Deliverable:** `buildTodayViewModel` populates `activeBreastfeed` when `today.lastFeed` is an
active breastfeed, otherwise null. `+page.svelte` renders a compact pill above the quick actions
showing running (side + live elapsed off the existing `now` tick) vs paused, and the Feed
quick-action's existing `activeBreastfeed` branch starts routing into the session. `ActiveBreastfeed`
is redefined per the contract and the dead `BreastfeedSegment` / `'L' | 'R'` `BreastSide` types are
deleted. The stale "deliberately always null" comment on `TodayViewModel` is narrowed to
`awakeSince`.

**Contract:** `$lib/types` `ActiveBreastfeed` and the `today.activeFeed` copy.

**Behaviors to cover with tests:** No frontend test runner — verify by gate plus a manual pass of
AC9: with a running session the pill shows the side and climbing elapsed time and Feed goes straight
to the breastfeed screen; after pause it reads paused and stops climbing; after finish the pill is
gone and Feed goes to `/log/feed`.

**Gate:** `cd frontend && npm run check && npm run lint && npm run build` — no errors.

## Tests
- AC1 → T1 (pause leaves `EndTime` null) + T2 (`GET /today` still active after pause)
- AC2 → T1 (4 min → pause → 10 min → resume → 1 min → finish = left 5)
- AC3 → T1 (resume appends on the same side)
- AC4 → T1 (double pause / resume-while-running conflict, segments unchanged) + T2 (409)
- AC5 → T2 (other household, unknown id, deleted, non-breast, finished)
- AC6 → T4 (restore no longer requires `currentSide`; manual reload-during-pause pass)
- AC7 → T1 (finish from paused: `EndTime` = finish time, totals exclude trailing pause)
- AC8 → T4 (Pause/Resume swap, frozen card; manual pass)
- AC9 → T5 (indicator running vs paused, Feed routing; manual pass)
- AC10 → T1 (start/switch/finish with no pause serialises `Data` identically)

## Risks / trade-offs
- **`CurrentSide` semantics widen.** It becomes "the side the session is on" rather than "the open
  segment's side". This is what makes AC6/AC8 possible without a second new field, but every
  `BreastFeedSummary` consumer must tolerate a non-null `CurrentSide` with a null
  `CurrentSideStartedAt`. Today's only consumers are `toFeedDetail` (branches on `isActive` alone)
  and the breastfeed screen (T4 handles it) — the implementer should confirm no third reader exists
  before relying on this.
- **Paused card shows a different quantity than the running card** — side total instead of current
  segment elapsed. Deliberate: the running timer would otherwise freeze at `0:00` and hide the
  minutes already banked on that side. It is a static duration, visually distinct from the ticking
  timer, under a paused label.
- **No frontend test coverage.** `frontend/` has no test runner and adding one is out of scope, so
  T3–T5 are gated by `svelte-check`/eslint/build plus the manual passes named above. AC6, AC8 and
  AC9 are therefore verified by hand.
- **Long pauses are unbounded** — explicitly out of scope per the spec, so a paused session can sit
  open indefinitely, exactly like today's long-running session.
- **Rounding across a split segment.** `ClosedSegmentMinutes` rounds the *sum*, so splitting one
  side's time across two segments cannot drift more than the existing single-segment rounding.
  Worth one test assertion rather than a code change.

## Open questions
- None

## Amendments
- 2026-07-26 — T2 also modifies `backend/BabyTabs.Api/Events/EventEndpoints.cs`, adding `IsPaused`
  to `BreastFeedSummaryResponse` as a mechanical mirror of `CurrentSide`/`CurrentSideStartedAt`.
  The file was missing from the T2 list, but `GET /today` must emit `isPaused` for T2's own stated
  behavior and for the `$lib/events` `FeedSummary` contract in T3. Approved by Martin (orchestrator
  call, flagged in chat).
- 2026-07-26 — AC10 ("`Data` serialises identically") is asserted by field parity, not raw JSON
  string equality: Postgres `jsonb` reorders keys by length-then-lexicographic order independent of
  this feature, so a byte compare tests the driver, not the change.
- 2026-07-26 — `PauseBreastAsync` on a session with an empty segment list (no segments at all,
  distinct from the normal already-paused case where the last segment is closed) now returns
  `ConflictException("Breastfeed session has no segments to pause.")` instead of the generic
  "already paused" message. The three verbatim pause/resume conflict strings fixed in Public
  contracts are unchanged.
