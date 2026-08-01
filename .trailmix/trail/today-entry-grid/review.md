---
slug: today-entry-grid
waypoint: review
status: approved
updated: 2026-08-01
findings: M1:fixed L1:fixed L2:fixed L3:fixed
---

Scope: both trails on this branch reviewed as one change set — [[today-daily-summary]] (summary
card) and today-entry-grid (2×2 tile grid). No separate review artifact for the former.

Strengths: `buildDailyTotals` (frontend/src/lib/today-view-model.ts:92-119) correctly separates the running-sleep `now`-recompute from the breastfeed's server-served `durationMinutes`, clamps clock skew to zero, and skips diaper/vitaminD kinds without double-counting; the `StatusTile` button/div snippet split (frontend/src/lib/components/StatusTile.svelte:32-70) preserves every offline/pending/inert rule from mvp.md §12.3 with tests retargeted and passing; the i18n rename (`diaperSummary`→`dailySummary`, `vitaminDStrip`→`vitaminDTile`) leaves zero dead key references anywhere in `src/` (verified via grep). All stated verification gates (lint, check, format, both vitest projects) reconfirmed green during this review.

HIGH:
(none)

MEDIUM:
- M1 · frontend/src/routes/+page.svelte:266-274 · `diaperTileStatus`'s `meta` is now derived solely from `today.diaperCounts.total` (Stockholm-today-scoped), but `today.lastDiaper` (used for the `value`) is unbounded/not day-scoped → when the most recent diaper predates today (`diaperCounts.total === 0` but `lastDiaper` set), the tile now renders a diaper type with **no meta at all** — previously it always showed `formatRelativeTime(lastDiaper.at, now)` regardless of day. This is a real information-loss regression in a plausible case (checking Today before any diaper is logged that day), not covered by the dispatcher's "today's count instead of elapsed time" accepted decision, which only addresses what to show when a count exists → fix by falling back to `formatRelativeTime(today.lastDiaper.at, now)` when `diaperCounts.total === 0` but `lastDiaper` exists, mirroring how Sleep/Feed tiles never lose their time context.

LOW:
- L1 · frontend/src/lib/format.ts:110 vs .trailmix/trail/today-daily-summary/spec-plan.md:100-101 · plan's contract specifies `formatFeedTotal(totals): string` (one joined `"1h 05m · 180 ml"` string); implementation ships `formatFeedTotalLines(totals): string[]` instead, for a well-reasoned 360px-wrap reason documented in code comments → the sibling `today-entry-grid` trail modeled writing up an equivalent implementation-time correction directly in its spec-plan.md ("Corrected during implementation"); this trail's doc was never updated to match, so the shipped contract silently diverges from the written plan → add a short amendment note to today-daily-summary/spec-plan.md.
- L2 · frontend/src/lib/components/TodaySummaryCard.test.ts:93-115 · the "does not overflow a 360px viewport" test checks `scrollWidth > clientWidth` on `.summary-value`, but that CSS class has no `white-space: nowrap`/fixed height forcing truncation, so default text wrap already prevents horizontal overflow for any string length → the test can't actually fail under a real overflow regression (e.g. a value forced onto one line), only under an unrelated `nowrap` regression → strengthen by asserting line count/height against `.summary-values`'s `min-height: 2.4em` budget, or drop the misleading "no overflow" framing.
- L3 · frontend/src/lib/components/StatusTile.svelte:44,111-132 · the label-row `meta` fix (moving off the value line to fit 360px) has no automated width/overflow regression test analogous to the one added for `TodaySummaryCard` — the plan's mitigation was a one-time manual measurement ("Measure the real grid at 360px before calling T2 done") rather than a codified guard, so a future longer locale string or label could silently regress this without any test catching it.

Spec compliance:
- [x] Sleep/Feed/Diapers summary columns in tile order, running-sleep live elapsed, running-breastfeed served duration kept (today-daily-summary)
- [x] Diaper breakdown omits "0 nothing"; card hidden when all three empty (today-daily-summary)
- [x] `today.diaperSummary.*`/`vitaminDStrip.taken` keys fully removed, no dead references (today-daily-summary, today-entry-grid)
- [x] 2×2 grid, icon-left StatusTile, div-when-inert for taken vitamin D, offline/pending rules preserved and test-covered (today-entry-grid)
- [ ] Diaper tile always shows a time-context meta the way Sleep/Feed always do — not met when `lastDiaper` predates today and today's count is zero (see M1)

Verdict: With fixes — one real behavioral regression (M1, Diaper tile losing its meta line in the stale-last-diaper case) should be fixed before merge; the rest are documentation/test-rigor nits that don't block.
