---
slug: today-timeline-rows
title: Today timeline row restructure
created: 2026-07-26
updated: 2026-07-26
waypoint: spec-plan
status: approved
document: skipped
tasks: T1:done T2:done T3:done T4:done T5:done
---

# Spec + Plan: Today timeline row restructure

**Goal:** Make the Today timeline scan as a table. Every row lays out on the same four columns —
time, icon, details, avatar — with a time *range* for events that have a duration, and no
redundant event-name text, because a distinctive icon already names the event.

**Track:** collapsed Discuss+Plan (single screen, no backend change, no schema change, low risk).

## Current vs target

Today (all rows identical shape, name repeated in text):

```text
14:00  (●)  Breastfed 30 min · L15/R15   (M)
15:10  (▭)  Diaper · Pee                 (M)
09:30  (▮)  Bottle 90 ml                 (M)
11:20  (●)  Slept 1h 30m                 (M)
```

Target:

```text
14:00–14:30  (♡)  30 min · L15/R15       (M)
15:10        (▽)  Pee                    (M)
09:30        (⌷)  90 ml                  (M)
11:20–12:50  (☾)  1h 30m                 (M)
16:40 –      (☾)  25 min                 (M)   ← still running
```

## Decisions (locked)

1. **Time column.** Fixed-width, left-aligned, `tabular-nums`, so every start time sits on the
   same x and every icon sits on the same x.
   - Durational kinds (`sleep`, `breastfeed`), finished → `14:00–14:30` (en dash, no spaces).
   - Durational kinds, still running (`detail.isActive`) → `14:00 –` (en dash, trailing space).
     *Confirmed with the human over "start only" and "14:00–now".*
   - Point kinds (`bottle`, `diaper`) → `14:00`.
   - **Never** key off `endTime` alone: the backend writes `EndTime == StartTime` for bottle and
     diaper (`EfEventService.LogDiaperAsync`/`LogBottleAsync`), so a naive range would render
     `15:10–15:10`. Kind decides the shape; `endedAt` only supplies the end label.
2. **Details column.** Drop the event name from every row — the icon carries it.
   - sleep → `1h 30m` (bare `formatDuration`)
   - breastfeed → `30 min · L15/R15`
   - bottle → `90 ml`
   - diaper → `Pee`
   - Separator stays `·` (the app's existing separator everywhere else), not `•`.
3. **Icons.** New line-art set: `fill="none"`, `stroke={color}`, `stroke-width` default 1.6,
   round caps/joins, `viewBox="0 0 18 18"`. Sage for sleep, peach for feeds, grey for diaper.
   *Confirmed with the human over filled shapes and emoji.*
4. **Stat cards keep their names.** The "Last feed" card must still read `Bottle 90 ml` /
   `Breast · L15/R15` — it has no icon to disambiguate. So the name-bearing strings move to
   `today.stats.*` instead of being deleted along with the timeline ones.

## Global constraints

- Follow `.github/instructions/frontend.instructions.md` → references `02-components.md`,
  `04-styling.md`, `06-i18n.md`.
- Every user-facing string goes through `$lib/i18n/locales/en.ts`, including the `–` range
  separator. No literals in components or `format.ts`.
- Icons keep the repo's icon contract: single inline `<svg>`, `size`/`color`/`strokeWidth` props,
  token-based color defaults. No icon library.
- Colors come from `--color-*` tokens; no new hex values.
- Dark-mode only. No new radii or spacing outside the `--radius-*` tokens.

## File map

- `frontend/src/lib/types.ts` — Modify — `TimelineEvent` gains `endedAt: string | null`.
- `frontend/src/lib/today-view-model.ts` — Modify — populate `endedAt` from `EventResponse.endTime`,
  forced to `null` when the detail reports `isActive`.
- `frontend/src/lib/i18n/locales/en.ts` — Modify — add `today.timeline.timeRange` /
  `timeRangeOngoing`; strip names from `timeline.breastfeed` + `timeline.bottle`; delete
  `timeline.slept` + `timeline.diaper`; move `timeline.breastfeedShort` → `stats.breastSummary` and
  add `stats.bottleSummary`.
- `frontend/src/lib/format.ts` — Modify — add `formatEventTime(event)`; rewrite
  `formatEventDescription` to emit name-free details; repoint `formatFeedSummary` at the new
  `stats.*` keys.
- `frontend/src/lib/components/icons/SleepIcon.svelte` — Rewrite — outlined crescent moon.
- `frontend/src/lib/components/icons/BreastIcon.svelte` — Rewrite — outlined circle + **centered**
  filled nipple dot (`cx/cy 9`, `r 1.3`). The first draft placed the dot off-centre near the
  outline; the human corrected it to concentric.
- `frontend/src/lib/components/icons/BottleIcon.svelte` — Rewrite — outlined bottle (nipple, collar
  ring, rounded body).
- `frontend/src/lib/components/icons/DiaperIcon.svelte` — Rewrite — outlined nappy (waistband +
  tapered crotch).
- `frontend/src/routes/+page.svelte` — Modify — row becomes a CSS grid; time cell renders
  `formatEventTime`; icon sizes bumped for the new line-art glyphs.
- `MoonIcon.svelte` — **unchanged.** It sits on a filled sage quick-action button where a solid
  glyph is correct; only `SleepIcon` goes line-art.

## Contracts

```ts
// types.ts
export interface TimelineEvent {
	id: string;
	at: string;              // ISO start
	endedAt: string | null;  // ISO end; null when the event is still running
	detail: EventDetail;
	loggedByInitial: string;
}

// format.ts
/** Time-column label: "14:00–14:30" (finished), "14:00 –" (running), "14:00" (point event). */
export function formatEventTime(event: TimelineEvent): string;
```

```ts
// en.ts — today.timeline
timeRange: (start: string, end: string) => `${start}–${end}`,
timeRangeOngoing: (start: string) => `${start} –`,
breastfeed: (duration, firstLabel, firstMin, secondLabel, secondMin) =>
	`${duration} · ${firstLabel}${firstMin}/${secondLabel}${secondMin}`,
bottle: (amountMl: number) => `${amountMl} ml`,
// removed: slept, diaper, breastfeedShort

// en.ts — today.stats (name-bearing, for the Last-feed card)
bottleSummary: (amountMl: number) => `Bottle ${amountMl} ml`,
breastSummary: (firstLabel, firstMin, secondLabel, secondMin) =>
	`Breast · ${firstLabel}${firstMin}/${secondLabel}${secondMin}`,
```

## Row layout

`.timeline-row` becomes a grid instead of a flex row:

```css
grid-template-columns: 84px 26px minmax(0, 1fr) 22px;
gap: 10px;
align-items: center;
```

- 84px holds `14:00–14:30` at 12.5px `tabular-nums` with headroom.
- Total fixed width 84+26+22 + 3×10 gap = 162px, leaving ~200px for details at the 402px design
  width — enough for `1h 30m · L15/R15`.
- The delete-confirm block currently relies on `flex: 1`; under grid it must become
  `grid-column: 3 / -1` or it will collapse into the details column and push the avatar out.

## Tasks

- **T1** — `types.ts` + `today-view-model.ts`: add and populate `endedAt` (null when active).
- **T2** — `en.ts`: add/strip/move the keys per Contracts.
- **T3** — `format.ts`: `formatEventTime`, name-free `formatEventDescription`, repointed
  `formatFeedSummary`.
- **T4** — four icon rewrites, line-art.
- **T5** — `+page.svelte`: grid row, time cell, icon sizing; confirm-block `grid-column`.

## Verification

No test runner exists in `frontend/` (no vitest/playwright in `package.json`) — this is a visual
change with no new logic branch worth standing a harness up for. Gates:

- `npm run check` (svelte-check) — clean. The `endedAt` addition and the removed locale keys are
  both type-breaking by design, so this is the real regression net.
- `npm run lint` — clean.
- `npm run format:check` — clean.
- Manual: render the four icons side by side at 12/18/34px and eyeball legibility at 12px; load
  Today with at least one finished sleep, one running sleep, one breastfeed, one bottle, one
  diaper, and confirm the icon column is pixel-aligned across all five.

### Results (2026-07-26)

`check`, `lint`, `format:check`, `npm run build` — all clean.

Ran the real `buildTodayViewModel` + `formatEventTime` + `formatEventDescription` (vite SSR bundle,
`$lib/i18n/state.svelte` stubbed to the real `en` dictionary) against a live `/today` + `/events`
payload from `docker compose up`, seeded with all eight shapes:

```text
17:30 –      [sleep     ]  2 min
16:05        [diaper    ]  Nothing
13:20        [diaper    ]  Both
12:05        [bottle    ]  90 ml
11:15        [diaper    ]  Poop
10:40        [diaper    ]  Pee
09:30–09:52  [breastfeed]  22 min · L14/R8
07:15–09:05  [sleep     ]  1h 50m
```

Confirms the central risk: the server really does return `endTime == startTime` for bottle and
diaper (`12:05` / `12:05`), and keying the time column off `detail.kind` renders them as instants
rather than `12:05–12:05`. Stat card still reads `Bottle 90 ml`.

Widest time label is 11 chars; Inter at 12.5px puts that at ~69px, inside the 84px column.
Built CSS in `wwwroot` carries `84px 26px minmax(0,1fr)`, `tabular-nums`, `grid-column:3/-1`.

### Follow-up fix: next-day marker

Testing surfaced a case the spec missed. A night sleep is bucketed onto its *start* day
(`EfEventService.cs:81` filters on `StartTime`), so 22:00→06:00 rendered as `22:00–06:00` — a range
that reads backwards. The duration still disambiguated it, but the primary column looked wrong at a
glance, on the most common sleep row in the app.

Added `today.timeline.timeRangeNextDay` and `localDaysSpanned()` in `format.ts`; the row now reads
`22:00–06:00+1`. Time column widened 84px → 96px to fit the marker.

The day comparison is deliberately **local, not UTC** — both ends print through `formatClockTime`,
which renders in the viewer's timezone, so the rollover the viewer perceives is a local-midnight
crossing. Verified across timezones on the same event (22:00Z → 06:00Z):

```text
UTC                  22:00–06:00+1     crosses local midnight
Europe/Stockholm     00:00–08:00       same local day — correctly unmarked
America/New_York     18:00–02:00+1     crosses local midnight
Asia/Tokyo           07:00–15:00       same local day — correctly unmarked
```

A UTC comparison would have marked Stockholm and Tokyo wrongly.

**Still unverified:** actual browser rendering. No headless browser is installed in this
environment, so icon legibility at 14px rests on the standalone SVG preview the human approved,
not on a screenshot of the running app.

## Out of scope

- `docs/mvp.md` §8.8/§9.3/§10.3 still show the old `14:00 Breastfed 17 min · R 9 / L 8` timeline
  format. Stale after this change — flag for the Document waypoint, don't fix here.
- The "See all" full-timeline screen is not implemented yet; nothing to align there.
- Stat cards, hero card, diaper summary, and the active-feed pill are untouched.
