---
slug: today-polish-and-query-collapse
title: Today/Feed UX polish + GET /today query collapse
created: 2026-07-29
updated: 2026-07-29
waypoint: spec-plan
status: approved
tasks: T1:done T2:done T3:done T4:done T5:done T6:done
document: done
---

## Problem

Five items raised from using the app:

1. **Timeline `+1` suffix is noise.** `formatEventTime` appends `+1` to a range that crosses local
   midnight (`frontend/src/lib/format.ts:151`, via `localDaysSpanned`). No event in this app ever
   spans more than one night, so `22:00–04:00` is unambiguous on its own.
2. **Too much air between the timeline's time column and its icon.** `.timeline-row` uses a fixed
   `96px` time column plus a `10px` gap (`frontend/src/routes/+page.svelte:821`). The `96px` was
   sized to fit `22:00–06:00+1`; without the `+1` it's ~22px of dead space.
3. **Home's "Last feed" reports the wrong instant.** The card renders
   `formatRelativeTime(today.lastFeed.at, now)` (`frontend/src/routes/+page.svelte:471`), and `at`
   is the feed's **start** time (`EfEventService.MapFeed` /`MapBreastFeedSummary`,
   `backend/BabyTabs.Infrastructure/Events/EfEventService.cs:646,666`). A 40-minute breastfeed that
   ended 5 minutes ago reads "45 min ago". It should report when the feed **stopped**.
4. **Starting a breastfeed costs 3 taps.** Home → Feed → Breast → Start left/right. `/log/feed` is a
   pure two-option chooser (`frontend/src/routes/log/feed/+page.svelte`) that already fetches
   `getToday` — so it already holds `suggestedNextBreastSide` and could start the session itself.
5. **`GET /today` does 7 sequential DB round trips** in `EfEventService.GetTodayAsync`
   (`backend/BabyTabs.Infrastructure/Events/EfEventService.cs:22`) — ~250ms of its 319ms p50, at
   ~36ms per round trip to Neon in Frankfurt:

   | # | Query | Source |
   |---|---|---|
   | 1 | `Babies` single | `ResolveAuthorizedBabyAsync:594` |
   | 2 | `HouseholdMembers` any | `ResolveAuthorizedBabyAsync:600` |
   | 3 | last `Sleep` event | `:30` |
   | 4 | last `Feed` event | `:36` |
   | 5 | last `Diaper` event | `:42` |
   | 6 | 50 recent completed feeds | `GetLastCompletedBreastDataAsync:677` |
   | 7 | today's diaper events | `ComputeDiaperCountsAsync:561` |

## Decisions (human, this session)

- **Item 4 shape:** inline start L/R on `/log/feed` + Bottle stays a link below. 3 taps → 2.
- **Item 5 depth:** collapse 7 → 3 round trips with pure EF LINQ. No raw SQL, no
  `IDbContextFactory`/`Task.WhenAll` (rejected: new DI registration, contexts to dispose, and Neon
  per-context connection setup can eat the win).

## Fix

### T1 — Drop the `+1` day marker

- `frontend/src/lib/format.ts` — `formatEventTime` returns `range` directly; delete the
  `localDaysSpanned` helper and its doc comment.
- `frontend/src/lib/i18n/locales/en.ts:162` — delete the now-unused `timeRangeNextDay` key.
  (`en` is the only locale.)
- `frontend/src/routes/+page.svelte:835` — update the `.timeline-time` comment: the widest label is
  now `22:00–06:00`.

### T2 — Tighten the time↔icon gap

- `frontend/src/routes/+page.svelte:821` — `.timeline-row`:
  `grid-template-columns: 96px 26px minmax(0, 1fr) 22px` → `80px 26px minmax(0, 1fr) 22px`, and
  `gap: 10px` → `8px`. ~18px tighter between time and icon.
- Fixed px (not `auto`) is deliberate: each `.timeline-row` is its **own** grid, so an
  intrinsically-sized column would differ per row and break the table alignment the existing
  comment calls for.
- **Verify in the running app** with the longest label (`22:00–06:00`, a completed night sleep):
  `.timeline-time` is `white-space: nowrap`, so an over-tight column overflows into the icon
  instead of wrapping. Widen back toward 84px if it clips.

### T3 — "Last feed" reports the stop time

Backend-only; the frontend already renders whatever `at` carries.

- `EfEventService.MapFeed:646` (bottle) and `MapBreastFeedSummary:664` (breast) — pass
  `feedEvent.EndTime ?? feedEvent.StartTime` as `At` instead of `feedEvent.StartTime`.
  - Bottles store `EndTime == StartTime`, so their value is unchanged.
  - `MapBreastFeedSummary` is also the return shape of the breast start/switch/pause/resume
    endpoints — all of those are by definition active (`EndTime` null), so they keep falling back
    to `StartTime`. No contract change for them.
- `backend/BabyTabs.Domain/Events/TodaySummary.cs` — update the `At` XML docs on `FeedSummary`,
  `BottleFeedSummary`, and `BreastFeedSummary`: "when the feed ended; falls back to the start while
  the session is still active".
- Note: which feed is "last" is still chosen by `StartTime DESC` (`:36`) — unchanged, and
  consistent with the sleep/diaper summaries.
- **Test** (`BabyTabs.Api.IntegrationTests/EventServiceTests.cs`): a completed breastfeed started
  at T and finished at T+30m ⇒ `summary.LastFeed.At == T+30m`. Existing bottle assertions must stay
  green untouched.

### T4 — Inline breastfeed start on `/log/feed`

- New `frontend/src/lib/components/BreastStartButtons.svelte` — the suggestion banner plus the
  Start Left / Start Right pair, suggested side first and styled `primary`, per-button `Spinner`
  while its own start is in flight, disabled when offline or a start is pending. Props:
  `suggestedSide`, `startingSide`, `disabled`, `onstart(side)`. This is lifted verbatim from
  `log/feed/breastfeed/+page.svelte:246-295` so the side-ordering logic exists once, not twice.
- `frontend/src/routes/log/feed/+page.svelte`:
  - Keep the existing active-session redirect to `/log/feed/breastfeed`.
  - Capture `today.suggestedNextBreastSide ?? 'left'` from the `getToday` it already makes — no new
    request.
  - Render `<BreastStartButtons>` above the Bottle option; on start, `await startBreastfeed(baby.id,
    side)` then `goto(resolve('/log/feed/breastfeed'))`. Errors land in a
    `<p role="alert" class="error">` slot, matching the other log screens.
  - Drop the "Breast" chooser button and its `.option.bordered` rule.
- `frontend/src/routes/log/feed/breastfeed/+page.svelte` — swap its inline side-step markup for
  `<BreastStartButtons>`. The `side` step stays reachable: it's the direct-URL/refresh path and the
  target of the back button from the active screen.
- `frontend/src/lib/i18n/locales/en.ts` — delete `log.feed.breastTitle` / `log.feed.breastSubtitle`
  (only consumer was the removed chooser button). `log.breastfeed.*` keys are reused as-is.
- The active-session screen and the Home "Feed" quick action are untouched.

### T5 — `GET /today`: 7 round trips → 3

All in `backend/BabyTabs.Infrastructure/Events/EfEventService.cs`. Behavior is unchanged; the
existing integration tests (real Postgres via Testcontainers) are the correctness gate and also
prove every new expression actually translates.

**a. Auth: 2 → 1** (`ResolveAuthorizedBabyAsync`) — one query projecting the baby plus a correlated
membership `Any`:

```csharp
var row = await db.Babies.AsNoTracking()
    .Where(b => b.Id == babyId)
    .Select(b => new { Baby = b, IsMember = db.HouseholdMembers
        .Any(m => m.UserId == userId && m.HouseholdId == b.HouseholdId) })
    .SingleOrDefaultAsync(ct);
```

Keeps the 404-before-403 ordering. This helper is on **every** `IEventService` method, so the
saving lands across all event endpoints, not just `/today`.

**b. Last-event-per-type: 3 → 1** — `Concat` of three `Take(1)` operands, which EF Core 10
translates to one `UNION ALL` of subqueries:

```csharp
IQueryable<BabyEvent> LatestOfType(EventType type) => db.Events.AsNoTracking()
    .Where(e => e.BabyId == babyId && e.Type == type && e.DeletedAt == null)
    .OrderByDescending(e => e.StartTime)
    .Take(1);

var latest = await LatestOfType(EventType.Sleep)
    .Concat(LatestOfType(EventType.Feed))
    .Concat(LatestOfType(EventType.Diaper))
    .ToListAsync(ct);
```

then split by `Type` in memory. Served by the existing `(BabyId, Type, StartTime)` index
(`AppDbContext`), so each operand is still an index-backed single-row lookup.

**c. Breast recommendation + diaper counts: 2 → 1** — same `Concat` trick over the two remaining
reads, split by `Type` afterwards. The operands filter on disjoint `EventType` values (`Feed` vs
`Diaper`), so the split is total and unambiguous.

First, **push the breast filter into SQL** and drop the 50-row lookback. `Data` is mapped `jsonb`
(`AppDbContext.cs:96`) and the discriminator is a top-level `feedType`, so containment translates:

```csharp
IQueryable<BabyEvent> LastCompletedBreastFeedQuery(Guid babyId) => db.Events.AsNoTracking()
    .Where(e => e.BabyId == babyId && e.Type == EventType.Feed && e.EndTime != null
        && e.DeletedAt == null
        && EF.Functions.JsonContains(e.Data, """{"feedType":"breast"}"""))
    .OrderByDescending(e => e.StartTime)
    .Take(1);
```

→ `data @> '{"feedType":"breast"}'`. Delete the `RecentCompletedFeedLookback` constant and the
in-memory type scan (`EfEventService.cs:16-19,684-696`). This fixes a **pre-existing** silent bug
as a side effect: 50 consecutive completed *bottle* feeds since the last breastfeed made the old
query return `null`, degrading the recommendation to "left" with no signal. The existing
`(BabyId, Type, StartTime)` index still drives the descending scan; containment filters on the way
past and stops at the first match.

- Extract the two query builders (`LastCompletedBreastFeedQuery`, `TodaysDiapersQuery`); make the
  consumers pure over the materialized list — `PickLastCompletedBreastData(IEnumerable<BabyEvent>)`
  (now just "the single `Feed` row, if any") and `ComputeDiaperCounts(IReadOnlyList<BabyEvent>)`.
- Keep a thin async `GetLastCompletedBreastDataAsync` wrapper — `GetBreastRecommendationAsync:364`
  and `StartBreastAsync:387` still call it standalone and must not regress.
- **Ordering:** a `UNION ALL` gives **no** guaranteed outer row order (it's an `Append`; inner
  `ORDER BY`s survive only incidentally, and Parallel Append can interleave). With the breast
  operand reduced to one row there is no internal order left to lose, and diaper counts are
  order-independent tallies — so no in-memory re-sort is needed here. Still split the T5b and T5c
  results by `Type`, **never** by position.
- **Prove during implement:** `EF.Functions.JsonContains` is typed `(object, object)` and the
  method exists in Npgsql 10.0.2, but that this expression binds against a `string` property mapped
  to `jsonb` is unverified. A translation failure is loud (first integration test errors), not
  silent — but confirm it before building on it.
- **Test:** log a completed breastfeed, then >50 completed bottles, then assert
  `SuggestedNextBreastSide` still reflects the breastfeed. Red against the old lookback, green
  after. This is the regression the constant was hiding.

## Verification

- `cd backend && dotnet build && dotnet test` — full suite green, no changed assertions except the
  new T3 test.
- `cd frontend && npm run check && npm run lint` — green.
- Manual, in the running app:
  - Timeline shows `22:00–06:00` with no `+1`, and the time column sits visibly closer to the icon
    without clipping.
  - "Last feed" on Home counts from when the feed stopped (log a breastfeed, finish it, check the
    card reads ~"just now" rather than the session length).
  - Home → Feed → Start Left starts a session and lands on the active screen — 2 taps.
- Perf: re-measure `GET /today` p50; expect ~319ms → ~175ms (4 round trips removed × ~36ms).

### T6 — Active feed moves from the pill into the "last feed" card

Added after the plan was approved (human request, 2026-07-29). Chosen shape: "Feeding now" label +
peach tint.

- `frontend/src/routes/+page.svelte` — delete the `.active-feed-pill` block and its CSS. In
  `.stat-row`, render an `.stat-card.active-feed` when `today.activeBreastfeed` is set, `:else if`
  falling through to the existing last-feed card. Slots: label `Feeding now`, value
  `Breast · {side}`, time = live elapsed on the current side, or `Paused`.
- Gating: the stat row was `{#if hasEvents}`. A session started before midnight has no events on
  today's date, so the row is now `{#if hasEvents || today.activeBreastfeed}` — `hasEvents` still
  guards the rest, since that gate exists to keep yesterday's last-feed off a fresh morning and a
  running session cannot be stale. Empty-state card gains `&& !today.activeBreastfeed` so it can't
  render beside a live one. Diaper-summary block drops its redundant `hasEvents` wrapper (a
  non-zero today-count already implies events today).
- `frontend/src/lib/i18n/locales/en.ts` — `today.activeFeed` becomes `{ label, summary(side),
  paused }`, replacing the pill's `running`/`paused` sentence builders.
- `frontend/src/lib/today-view-model.ts` — update the `toFeedDetail` comment; it described the pill
  as owning the active state.

## Amendments

- **2026-07-29 — T2 sizing approach changed** (implementer; not yet human-reviewed). The plan set a
  fixed `80px` time column. Inter is loaded from Google Fonts (`app.html`), so offline — a state
  this PWA explicitly handles — the label renders in a system fallback with different metrics, and
  any hardcoded width is a guess that clips on some platforms. Replaced with a `subgrid`: the grid
  moves to `.timeline-list` with an `auto` first track, and `.timeline-row` inherits the tracks. The
  column now sizes to its own widest content while staying aligned across rows, so the magic number
  and the "widen back toward 84px if it clips" caveat both go away. Needs Chrome 117+/Safari 16+.
- **2026-07-29 — T3 test asserts with tolerance** (implementer). Postgres `timestamptz` keeps
  microseconds while `DateTimeOffset` keeps 100ns ticks, so an exact `Assert.Equal` on a
  round-tripped instant fails on truncation alone. Compared with a 1ms tolerance; the start and end
  candidates are 30 minutes apart, so it cannot mask the bug under test.

## Out of scope

- Multi-day event support (item 1 assumes it stays impossible — no guard is added).
- Reworking `formatRelativeTime`, the diaper-count aggregation (still counted in memory because the
  pee/poop flags live in the JSON `Data` column), or `/events` (already a single query).
- A GIN index on `Events.Data`. The `@>` filter in T5c rides the existing
  `(BabyId, Type, StartTime)` index and stops at the first match; at newborn data volumes a
  dedicated jsonb index would cost more on write than it returns on read.
- The `awakeSince` dead field in `today-view-model.ts:22` — pre-existing, untouched.
