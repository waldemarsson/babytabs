---
slug: today-daily-summary
title: Daily summary card on Today
created: 2026-08-01
updated: 2026-08-01
waypoint: spec-plan
status: approved
document: skipped
tasks: T1:done T2:done T3:done
---

# Daily summary card on Today — spec + plan

Collapsed track: the two design choices this needed (layout, and whether a running sleep counts)
were settled with the human up front, so Discuss and Plan fold into this one artifact.

**Problem / why:** Today answers "what happened last?" three times over (the Sleep/Feed/Diaper
tiles) but never "how much today?". A caregiver handing over to the other one has no
day-level number for sleep or feeding to report — only diapers, and only as a card
(`Diapers today`) that gives one of the three categories a summary the other two don't get.

**In scope:**
- One summary card covering all three categories: sleep total, feed total, diaper total.
- Deleting the `Diapers today` card, whose content is absorbed into the new card's diaper column.

**Out of scope:**
- Any backend change. Every number is derivable from responses Today already fetches.
- Multi-day history, averages, trends, charts, a "yesterday" comparison.
- Summarising vitamin D (the strip above already says taken/not taken for the day).

## Decisions (settled with the human)

1. **Layout B — three columns**, in the same Sleep / Feed / Diapers order as the status tiles
   directly above, so the eye maps summary → tile without a second label system:
   ```
   TODAY SO FAR
     Sleep          Feed            Diapers
     6h 42m         1h 05m·180ml    7
     4 naps         6 feeds         5 pee·3 poop
   ```
2. **A running sleep counts its elapsed time so far**, so the total ticks up live during a nap
   rather than reading stale for two hours.

## Behaviour

**Sleep column.** Total of today's sleep events. A finished sleep contributes its served
`durationMinutes`; the running one (`endedAt === null`) is recomputed locally as `now - at` so it
ticks with the route's existing 30s `now` interval instead of freezing at whatever the last fetch
returned. Sub-line: nap count.

**Feed column.** Breastfeed minutes and bottle millilitres are different units and are **not**
merged — the value is `1h 05m · 180 ml`, dropping whichever half is zero (`180 ml` on a
bottle-only day, `1h 05m` on a breast-only day). Sub-line: feed count, counting both kinds.

Unlike sleep, a running breastfeed keeps its **served** `durationMinutes`. The backend sums the
session's per-side segments including the open one
(`EfEventService.MapFeedDetail`/`SegmentMinutesIncludingOpen`), which correctly excludes paused
time; recomputing `now - at` on the client would count the pauses. Accepted trade: the feed total
is live-as-of-last-fetch, not live-per-tick. Sleep can be recomputed precisely because it has no
pause concept.

**Diapers column.** `diaperCounts` straight from `/today` (unchanged from the card being
deleted). Value: total. Sub-line: `5 pee · 3 poop`, plus `· 2 nothing` only when non-zero — the
old card always printed all three, which spent a line on `0 nothing` most days.

**Empty states.** A column with nothing logged shows `—` and omits its sub-line. The card itself
is hidden when all three are empty, so a fresh morning shows the existing "Nothing logged yet
today" card alone rather than a card full of dashes next to it.

**Day boundary.** Totals come from today's event list only — the same Stockholm-day bucketing the
timeline beneath already uses. A nap from 22:00–06:00 therefore counts entirely toward yesterday,
so the sleep total reads low on an early morning. This is deliberate: the card and the rows below
it must describe the same set of events, or the card looks wrong to anyone who counts. Worth
revisiting if it annoys in use — a rolling 24h window would need a second fetch and would
disagree with the timeline.

## Plan

### Contracts

```ts
// today-view-model.ts
export interface DailyTotals {
	sleepMinutes: number;
	sleepCount: number;
	breastfeedMinutes: number;
	bottleMl: number;
	feedCount: number;
}

/** Totals for one day's timeline events. `now` resolves the running sleep only. */
export function buildDailyTotals(events: TimelineEvent[], now: Date): DailyTotals;
```

`DiaperCounts` is already on the view-model and is passed to the card as-is — no reason to copy
its four fields into `DailyTotals`.

```ts
// format.ts
/** ["1h 05m", "180 ml"], one line dropped when zero, ["—"] when both are. */
export function formatFeedTotalLines(totals: DailyTotals): string[];
/** "6h 42m", or "—" at zero. */
export function formatSleepTotal(minutes: number): string;
/** "5 pee · 3 poop", plus "· 2 nothing" when non-zero. */
export function formatDiaperBreakdown(counts: DiaperCounts): string;
```

**Corrected after implementation:** this contract originally read
`formatFeedTotal(totals): string`, returning the joined `"1h 05m · 180 ml"`. Rendering the real
card at 360px killed it — the joined string wrapped mid-value, which pushed the feed column's
sub-line a line below its two neighbours and broke the card's shared baseline. Minutes and
millilitres now get a line each by design, and `SummaryColumn.values` is a list for that reason;
every column renders a fixed two-line value block so the three metas stay aligned.

### File map

| File | Change |
|---|---|
| `lib/today-view-model.ts` | + `DailyTotals`, `buildDailyTotals` |
| `lib/today-view-model.test.ts` | + totals cases (running sleep, mixed feeds, empty day) |
| `lib/format.ts` | + the three formatters above |
| `lib/format.test.ts` | + their cases |
| `lib/components/TodaySummaryCard.svelte` | new — presentational, takes preformatted strings |
| `lib/components/TodaySummaryCard.test.ts` | new — component test |
| `lib/i18n/locales/en.ts` | + `today.dailySummary.*`; − `today.diaperSummary.*` |
| `routes/+page.svelte` | wire the card in; delete the diaper card + its 4 CSS rules |

The card follows `TodayStatusPanel`'s split: the route owns `now` and the `format.ts` calls and
hands down finished strings; the component only lays them out. That keeps the component test free
of clock stubbing.

### Tasks

- **T1** — `buildDailyTotals` + unit tests. Gate: `today-view-model.test.ts` green.
- **T2** — the three formatters + unit tests. Gate: `format.test.ts` green.
- **T3** — `TodaySummaryCard.svelte` + component test, i18n keys, route wiring, delete the old
  diaper card and its CSS. Gate: full verify (lint, check, both test projects).

### Risks

- **Column overflow on a narrow phone.** `1h 05m · 180 ml` in a third of a 360px viewport is the
  tightest string on the card. Mitigation: the sub-line is already the smaller type, and the
  value can wrap to two lines without breaking the grid. Check at 360px before calling T3 done.
- **Double-counting a feed.** Nothing today distinguishes a breastfeed event from its own active
  session in the timeline — verify a running breastfeed appears exactly once in `events`.
