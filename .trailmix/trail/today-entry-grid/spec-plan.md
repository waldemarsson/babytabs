---
slug: today-entry-grid
title: Entry-point tiles as a 2x2 compact grid
created: 2026-08-01
updated: 2026-08-01
waypoint: spec-plan
status: approved
document: done
tasks: T1:done T2:done
---

# Entry-point tiles as a 2×2 compact grid — spec + plan

Collapsed track: the layout was chosen from measured mockups before this was written, so Discuss
and Plan fold into one artifact. Follows [[today-daily-summary]] on the same branch — that trail
added a day-total card below the tiles, which is what makes the top of the screen too tall.

**Problem / why:** Today's entry points cost 186px at 360px wide — a 110px row of three tiles plus
a 60px full-width vitamin D strip, with a 16px gap between them. Measured, not estimated. The new
summary card adds another 118px below that, so the screen now spends most of a phone's first
viewport before reaching the timeline. The tiles are also taller than they need to be: each stacks
a 26px icon *above* three lines of text, spending 31px per tile on vertical icon placement alone.

**In scope:**
- Sleep / Feed / Diaper / Vitamin D as one 2×2 grid of compact cells.
- Vitamin D demoted from a full-width strip to a peer cell.
- `StatusTile` restructured icon-left, with value and meta on one line.

**Out of scope:**
- The summary card's own height, and its diaper-column overlap with the Diaper tile. Reviewed
  after this is on screen — the human's explicit call.
- The hero cards for a running sleep/breastfeed. They only appear while a session runs.
- Any behaviour change: offline rules, pending spinners, the taken/untaken vitamin D split and
  its no-toggle-off rule all survive exactly as they are.

## Decisions

**Layout A**, chosen from four measured options:

```
┌─────────────────────┬─────────────────────┐
│ (☾) SLEEP           │ (🍼) FEED           │
│     Awake · 1h 24m  │      L10/R8 · 35m   │
├─────────────────────┼─────────────────────┤
│ (💧) DIAPER         │ (☀) VITAMIN D       │
│      Pee · 10m ago  │     Not given yet   │
└─────────────────────┴─────────────────────┘
```

Target ≈124px against today's 186px — roughly a third of the block. Two things pay for it: the
icon moves beside the text instead of above it, and `value`/`meta` collapse from two lines to one.

**Corrected during implementation:** the mockup joined them as `Awake · 1h 24m`, which measurement
killed — at 360px a tile's text slot is 115px, and `Nothing · 1h 05m ago` needs 182px, so the
ellipsis ate exactly the part being asked for. The meta moved to the *right end of the label row*
instead (`DIAPER … 1h 05m ago` above `Nothing`). Same single-line saving, nothing clipped, and the
elapsed time lands where the eye already scans for it. Measured result: **120px, tiles 55px tall**
(44px touch floor cleared), no clipped slot on any of the four.

Rejected, with the reason each lost:
- **One line per cell (~94px)** — cells land at ~42px, under the 44px touch-target floor, and
  every cell is a tap target. Padding back up to 44px erodes most of the gain over A.
- **A single row of four (~76px)** — four cells at 360px is ~79px each. Today's 113px tiles
  already ellipsize; the placeholders ("Not logged yet", "Not given yet") would not fit at all.
- **Four full-width rows (~184px)** — the most scannable, but saves nothing, which was the point.

A also *widens* each cell (~170px vs today's 113px), so it reduces truncation rather than adding
to it — the only one of the four options that does.

## Behaviour

Unchanged in every respect that isn't layout. Specifically preserved:
- Sleep tile is disabled offline **unless a session is running** (mvp.md §12.3 — stopping a timer
  must work offline); Feed and Diaper stay tappable offline because their own screens own that
  messaging.
- Sleep and Feed fill sage while their session runs; the sleep tile swaps `SleepIcon`→`MoonIcon`.
- A tile mid-write swaps its icon for a `Spinner` and sets `aria-busy`.
- Vitamin D taken is **inert** — not a disabled button, no element that can be clicked at all,
  because the correction path is delete-and-relog from the timeline. Untaken is a button, disabled
  while offline or while a post is in flight.

The one visible change beyond geometry: a tile's `meta` moves onto the label row instead of
occupying a line of its own. `TileStatus` keeps both fields, and the route keeps building them the
same way — where the two are placed is the tile's business, not the route's.

Vitamin D rides the same two slots once taken: clock time in `meta` (where every other tile puts
its time), caregiver name in `value`. That retires the `taken` joiner key rather than replacing it.

**Corrected again, after review — the tile is three rows, not two.** Sharing the label row cost
more than it saved: at 320px of screen content a tile's text column is ~101px, and a label beside
a meta left neither enough room, which forced the copy shorter than it wanted to be ("35 min"
instead of "35 min ago"). Each of label / value / meta now gets the full column on its own row,
tightened with 10px padding, 1px row gaps and a 10px label to pay for the extra line. Measured:
**145px grid, 67px tiles** (still 41px under the 186px the original row-plus-strip cost, and well
clear of the 44px touch floor).

Two strings still exceeded the ~101px value slot even with the full width and were shortened,
measured rather than guessed: `Not logged yet` needs 125px → **`Not yet`**, and
`Not given yet` needs 114px → **`Not given`**. The label directly above each supplies the context
the missing words carried. `Nothing yet` was rejected at exactly 101px — too tight to survive
font-rendering variance.

## Plan

### Contracts

`StatusTile`'s props are unchanged except that `onclick` becomes optional in behaviour as well as
in type: **a tile with no `onclick` renders as a `<div>`, not a disabled `<button>`.** That is what
lets vitamin D's taken state reuse the tile instead of keeping a parallel copy of its markup and
CSS. Shared content moves into an inner snippet so the two branches can't drift:

```svelte
{#snippet body()} … icon, label, value … {/snippet}
{#if onclick}
	<button type="button" class="status-tile" …>{@render body()}</button>
{:else}
	<div class="status-tile">{@render body()}</div>
{/if}
```

`TodayStatusPanel`'s props are unchanged — the route keeps passing the same three `TileStatus`
pairs plus the vitamin D summary, and does not learn about the grid.

### File map

| File | Change |
|---|---|
| `lib/components/StatusTile.svelte` | icon-left; three rows (label/value/meta); div-when-inert |
| `lib/components/TodayStatusPanel.svelte` | 2×2 grid; vitamin D becomes a fourth `StatusTile` |
| `lib/components/TodayStatusPanel.test.ts` | retarget the vitamin D selectors; assert the grid |
| `lib/i18n/locales/en.ts` | `vitaminDStrip` → `vitaminDTile`; − its `taken` joiner |

`routes/+page.svelte` is deliberately untouched.

### Tasks

- **T1** — `StatusTile` restructure (icon-left, joined value/meta, div-when-inert) + the i18n
  joiner key. Gate: component project green (existing panel tests must still pass).
- **T2** — `TodayStatusPanel` grid + vitamin D as a tile, i18n rename, test updates. Gate: full
  verify (lint, check, format, both test projects), plus a measured height at 360px.

### Risks

- **Silently regressing an offline or inert rule** while moving markup. Mitigation: the existing
  `TodayStatusPanel.test.ts` already asserts every one of them (disabled-offline, still-enabled
  while stopping, inert-once-taken, spinner-on-pending) — those tests are the safety net and must
  keep passing without being loosened to fit.
- **Vitamin D losing its visual distinction.** It currently gets a lavender icon tint the tiles
  don't have. As a peer cell it inherits the shared tile treatment; the `VitaminDIcon` glyph keeps
  its own colour, so the cell is still identifiable but quieter than the strip was. Flag on
  screen — reversible with one prop if it reads as too flat.
- **The 124px target is an estimate.** Measure the real grid at 360px before calling T2 done; if
  it lands materially above ~130px the padding needs another look.
