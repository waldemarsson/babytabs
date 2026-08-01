---
slug: today-entry-grid
waypoint: review
status: approved
updated: 2026-08-01
findings: M1:fixed L1:fixed L2:fixed L3:fixed M2:fixed L4:fixed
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

## Re-review (2026-08-01)

- M1 · held — `frontend/src/routes/+page.svelte:279-286` (`diaperTileStatus`) now falls back to `formatRelativeTime(today.lastDiaper.at, now)` when `diaperCounts.total === 0`, with a comment explaining the day-scope mismatch. Verified the `today.diaperCounts.total > 0` branch still uses `diaperCount`.
- L1 · held — `.trailmix/trail/today-daily-summary/spec-plan.md:108-113` now carries a "Corrected after implementation" note documenting `formatFeedTotal` → `formatFeedTotalLines` and why (360px wrap risk), matching the sibling trail's pattern.
- L2 · held — `frontend/src/lib/components/TodaySummaryCard.test.ts:88-124` replaced the vacuous `scrollWidth`/`clientWidth` check with a real budget assertion (`min-height: 2.4em` → `TWO_LINE_BUDGET_PX`) plus a meta-baseline-alignment check at 360px with the longest realistic values; this is a genuine regression guard now, not a tautology.
- L3 · held — `frontend/src/lib/components/TodayStatusPanel.test.ts:136-163` adds a 320px width guard checking `scrollWidth > clientWidth` across value/label/meta. Verified the 320px reasoning is correct (`.today` has 20px side padding on a 360px viewport, and the test renders the panel directly into a bare `body` with `margin:0`/global `box-sizing: border-box`, so 320px is the real content width). Empirically confirmed in a scratch copy: the test passes with generously stretched but still-plausible strings (`23h 59m`, `R120/L45`, `23h 59m ago`, `42 today`) and genuinely fails when a value grows further (`'Breastfeeding session'`) — so it is load-bearing, not decorative.

New findings from the three-row restructure:

MEDIUM:
- M2 · `.trailmix/trail/today-entry-grid/spec-plan.md` (Plan/Contracts section) vs `frontend/src/lib/components/StatusTile.svelte:40-49` · the approved spec-plan documents "meta moves onto the label row instead of occupying a line of its own" (2-line layout: label+meta share a row, value below) — the shipped code at HEAD is a fully separate 3-row layout (label / value / meta, each its own row) → this is the exact kind of implementation-time correction L1 required a written amendment for, but no amendment or new plan artifact exists for this larger, later design change → add a short "Corrected after implementation" note (or a new dated entry) to that spec-plan recording the 2-row→3-row change and why, so the doc doesn't silently misdescribe HEAD's actual design.

LOW:
- L4 · `frontend/src/lib/components/StatusTile.svelte:116-124` · `.status-tile-label` uses `white-space: nowrap` with no `overflow: hidden`/`text-overflow: ellipsis`, unlike its siblings `.status-tile-value`/`.status-tile-meta` which both get the full truncation treatment → a future longer label (copy change or, if a second locale is ever added, a longer translation of "Vitamin D"/"Diaper") would spill visibly past the tile's rounded edge instead of clipping cleanly like every other field does → currently harmless (all four labels are short, fixed English words, and the new 320px test would still catch the regression via `scrollWidth`), but the inconsistency is real → add the same `overflow:hidden; text-overflow:ellipsis;` pair for consistency.

Regression check on touch target / accessibility: computed tile height from the retuned CSS (10px padding + 3 text rows at 10px/14.5px/11px with 1.3/1.25/1.3 line-heights and 1px gaps) is ≈67px, matching the measurement taken during implementation and comfortably above the 44px minimum. `aria-busy`, `disabled`, and the button-vs-div split are unchanged logic, only re-wrapped into the shared `{#snippet body()}`; every offline/pending/inert-taken assertion traced against the current markup, no regression found. No dead `.status-tile-top` CSS or dead `diaperSummary`/`vitaminDStrip` i18n keys remain.

Verdict: With fixes — all four prior findings (M1, L1, L2, L3) are genuinely held, and the restructure itself introduces no functional or accessibility regression; M2 (undocumented plan drift for the 2-row→3-row redesign) should be closed with a short doc amendment before calling this done, and L4 is a minor style nit.
