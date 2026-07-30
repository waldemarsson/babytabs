---
slug: today-polish-and-query-collapse
waypoint: review
status: approved
updated: 2026-07-29
findings: M1:fixed M2:fixed M3:fixed M4:fixed L1:fixed L2:fixed L3
---
Strengths: the T5c jsonb pushdown (`EfEventService.cs:705`) fixes a live silent bug the plan didn't
set out to fix — the old 50-row lookback dropped the side recommendation entirely after enough
consecutive bottles — and it is pinned by a test verified red before the fix
(`EventServiceTests.cs:147`). The round-trip claim was checked against generated SQL rather than
asserted. `FeedSummaryAt` (`EfEventService.cs:670`) centralises the T3 change in one place with the
active-session fallback documented, so the breast start/switch/pause/resume contracts are provably
untouched. `ResolveAuthorizedBabyAsync:597` preserves 404-before-403 exactly while halving its cost
on every event endpoint. Both the T2 and T3 deviations are recorded as plan amendments rather than
applied silently.

HIGH:
- (none)

MEDIUM:
- M1 · `frontend/src/routes/+page.svelte:819,828-832` · `.timeline-row` is `grid-template-columns:
  subgrid` and declares `gap: 8px`, but its parent `.timeline-list` declares **no** gap. Per CSS
  Grid 2, gutters in a subgridded axis come from the parent; whether a subgrid's own `gap`
  overrides that is the part I could not verify here (no browser in this environment). If the
  parent's `0` wins, the time column and icon render flush against each other — a visible defect in
  precisely the spacing T2 existed to tune, and the T2 criterion is unverified either way. → Fix:
  also declare `column-gap: 8px` on `.timeline-list:819`. Correct under both readings, one line.
- M2 · `frontend/src/routes/log/feed/+page.svelte:53-54` · the new 2-tap path discards the
  `startBreastfeed` response and navigates to `/log/feed/breastfeed`, whose `$effect` immediately
  issues a second `getToday` to rediscover the session it just created. Starting a feed now costs
  `/today` + POST + `/today`. Not a bug, but this trail spent T5 removing round trips and this adds
  one back on the very flow T4 streamlined. → Fix: hand the returned `BreastSessionResponse` to the
  next screen (a module-level one-shot in `$lib/breastfeed.ts`, consumed before falling back to
  `getToday`), or accept it explicitly — the refetch is ~175ms post-T5, not the ~319ms it was.
- M3 · `backend/BabyTabs.Infrastructure/Events/EfEventService.cs:705-713` · behaviour regression on
  malformed data. The old loop skipped a completed breastfeed whose `data` failed to deserialize and
  kept scanning for the next valid one; the new query takes exactly the top matching row, so
  `ParseBreastData` returning null now means *no recommendation at all*. Reachable: a row can
  satisfy `data @> '{"feedType":"breast"}'` (valid jsonb, right discriminator) yet still throw on
  deserialize — e.g. `"segments": "oops"`. `EventDataParsing`'s own doc comment names exactly this
  scenario as what it exists to survive. → Fix: `Take(1)` → a small `Take(n)` picking the first row
  that parses, or accept the degrade explicitly in the summary comment.
- M4 · `backend/BabyTabs.Infrastructure/Events/EfEventService.cs:26-40` · the entire point of T5 is
  the round-trip count, and nothing pins it. I verified 3 commands by dumping SQL from a throwaway
  probe, then deleted the probe; a later refactor that re-splits these into 5 queries leaves all 247
  tests green. → Fix: a `DbCommandInterceptor` counting `ReaderExecuting` across one `GetTodayAsync`
  call, asserted `== 3`. ~25 lines in the test project.

LOW:
- L1 · `frontend/src/routes/log/feed/+page.svelte:54` · `goto()` is neither awaited nor caught, and
  `startPending`/`startingSide` are deliberately left set on the success path. Leaving them set is
  right — it prevents a double-start mid-navigation — but if `goto` rejects, the screen is stuck
  with both buttons disabled and no error shown. The sibling handler at
  `log/feed/breastfeed/+page.svelte:148` clears them in a `finally`. → Fix: `.catch()` restoring the
  two flags and setting `errorMessage`.
- L2 · `backend/BabyTabs.Api.IntegrationTests/EventServiceTests.cs:169-173` · the regression test
  seeds 60 bottles one per `SaveChangesAsync`, each in its own DI scope — 60 sequential round trips
  to Testcontainers Postgres. Suite still runs ~2s so not urgent, but it's the slowest test added.
  → Fix: seed the batch in one scope / one `SaveChangesAsync`.
- L3 · `frontend/src/routes/+page.svelte:457,509` · the new gating (`hasEvents || activeBreastfeed`
  on the stat row, `&& !activeBreastfeed` on the empty card) encodes a real behavioural rule —
  cross-midnight sessions stay visible, stale cards stay hidden — and the repo has no frontend tests,
  so nothing guards it. Pre-existing gap, not introduced here, but T6 is the first logic in this file
  subtle enough to deserve one.

Spec compliance:
- [x] T1 — `+1` marker and `localDaysSpanned` removed, `timeRangeNextDay` key deleted, comment updated
- [~] T2 — spacing tightened, but see M1; the plan's "verify in the running app" criterion is unmet
- [x] T3 — `At` is `EndTime ?? StartTime` for both feed kinds, docs updated, pinned by a new test
- [x] T4 — inline L/R start on `/log/feed`, shared `BreastStartButtons`, chooser + i18n keys removed
- [x] T5 — 7 → 3 round trips verified against generated SQL; lookback constant and its cliff gone
- [x] T6 — pill removed, active session renders in the stat card with peach tint, amendment recorded
- [ ] Manual acceptance (timeline spacing, 2-tap flow, "last feed" reading) — not performed; no
      browser or running stack available in this environment

Verdict: With fixes — M1 is a one-line change removing an unverifiable spec dependency from the one
task whose whole purpose was spacing; M3 is a narrow but real regression in error handling the
codebase explicitly cares about. M2 and M4 are judgement calls that deserve an explicit accept-or-fix
rather than silence.

## Re-review (2026-07-29)
- M1 · held — gutter moved to `.timeline-list:822` as `column-gap: 8px`; `.timeline-row` no longer
  declares `gap`, so the subgridded axis takes the parent's value under either reading of the spec.
  The unverifiable dependency is gone rather than resolved — still visually unconfirmed, but no
  longer *conditionally* wrong.
- M2 · held — `stashStartedSession`/`takeStartedSession` (`lib/breastfeed.ts:18-32`) hand the
  POST response to `log/feed/breastfeed/+page.svelte:80`, which now short-circuits its mount fetch.
  The 2-tap flow is `/today` + POST, down from `/today` + POST + `/today`. Stash is cleared on read,
  on the failure path, and by any full page load, so a stale session can't be replayed.
- M3 · held — verified red-green, not just green: with `BreastRecommendationCandidates` temporarily
  at 1 the new test fails `Expected "right" / Actual null`, reproducing the exact defect; at 5 it
  passes (`EventServiceTests.cs:180`). `PickLastCompletedBreastData:719` re-sorts before scanning,
  so the `UNION ALL` ordering hazard stays closed now that the operand returns >1 row.
- M4 · held — `TodayRoundTripTests.cs` asserts exactly 3 `DbCommand`s across one `GetTodayAsync`,
  via a `DbCommandInterceptor` on a purpose-built context. Independently corroborates the earlier
  SQL dump, and now fails if anyone re-splits the reads.
- L1 · held — `goto` is awaited inside the try (`log/feed/+page.svelte:60`); a rejection now clears
  both pending flags and surfaces `errorMessage` instead of stranding the buttons disabled.
- L2 · held — 60 seeds collapse to one `AddRange`/`SaveChangesAsync` via `SeedEventsAsync:1830`.
- L3 · open (not selected) — frontend gating logic still untested; repo still has no frontend tests.

No new findings: the M3 budget change keeps the round-trip count at 3 (M4's test proves it), and
skipping the mount fetch on the M2 path leaves `suggestedSide` unread only in the step where a
handed-off session is guaranteed to put the screen in `active`.

Verdict: Yes — all five selected findings verified fixed at the named lines, full suite green
(21/21 domain, 228/228 integration), with the manual in-app checks still outstanding.
