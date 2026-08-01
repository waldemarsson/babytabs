---
slug: vitamin-d-and-home-tiles
waypoint: review
status: approved
updated: 2026-08-01
findings: L1:fixed L2:fixed
---

# Review: Vitamin D daily dose and Today tile restructure

Strengths: the concurrency fix (`backend/BabyTabs.Infrastructure/Events/EfEventService.cs:679-717`, transaction-scoped `FOR UPDATE` + `CreateExecutionStrategy`) follows the exact precedent already established in `EfMagicLinkTokenService.cs:35-38` and is backed by a real concurrent-POST integration test (`VitaminDEndpointsTests.cs:88-106`) that asserts exactly one `200`/one `409`/one stored row; the DST-boundary theory test (`EventServiceTests.cs:2455` area, dates `2026-03-29`/`2026-10-25`) and the `TodayRoundTripTests.cs` 3-command regression test give real evidence the three-way UNION ALL and the plan's command budget both hold; `TodayStatusPanel.test.ts` and `Timeline.test.ts` exercise real Chromium DOM state (tag swap button→div, disabled/aria-busy, offline rules) rather than mocks; the plan's Amendments are accurately diagnosed — I independently re-checked the class for the same UTC-vs-Stockholm anchoring pattern and found none left uncorrected.

HIGH:
(none found)

MEDIUM:
(none found)

LOW:
- L1 · frontend/src/lib/styles/global.css:35 · `--color-lavender-tint-border` is defined but never referenced anywhere in `frontend/src` → dead token adds noise to the design-token surface → drop it, or use it on the vitamin D icon circle/strip for a border the way `--color-peach-tint-border` is used on the active-feed card.
- L2 · frontend/src/routes/+page.svelte:277-283 (`handleVitaminDAction`) · on a 409, the refresh-to-taken-state call is `await refreshTodayAndTimeline().catch(() => {})`, silently swallowing a refresh failure → if the network drops between the 409 and the refresh, the user sees neither the taken state nor an error, only a strip that still looks untaken and tappable-when-online → surface `vitaminDActionError` from that catch instead of discarding it.

Spec compliance:
- [x] AC1 — `EventType.VitaminD`, `EventTypeSets.TimelineKinds` (backend/BabyTabs.Domain/Events/EventType.cs, EventTypeSets.cs); Domain exhaustiveness test unweakened (45/45 green).
- [x] AC2 — `POST /api/v1/babies/{babyId}/vitamin-d`, `{"drops":5}`, server time, household scope, antiforgery (VitaminDEndpoints.cs, VitaminDEndpointsTests.cs).
- [x] AC3 — same-day conflict + concurrent-POST test with one stored dose (EfEventService.cs:661-717, VitaminDEndpointsTests.cs:88-106).
- [x] AC4 — `VitaminDSummary(EventId, At, LoggedByName)` on Today (TodaySummary.cs, EventEndpoints.cs).
- [x] AC5 — delete clears summary and permits re-log (EventServiceTests.cs, VitaminDEndpointsTests.cs:108-125).
- [x] AC6 — timeline row via `VitaminDDetailRecord`/`formatEventDescription` (Timeline.svelte, Timeline.test.ts:150-166).
- [x] AC7 — three-tile row, stat-row removed, no duplicated Feed/Diaper (+page.svelte diff, TodayStatusPanel.test.ts:72-78).
- [x] AC8 — one-tap sleep start/stop, offline rule preserved verbatim (+page.svelte:242-262, TodayStatusPanel.test.ts:111-140).
- [x] AC9 — Feed/Diaper callbacks preserved unchanged (+page.svelte:264-269).
- [x] AC10 — placeholder + populated tile states (TodayStatusPanel.test.ts:72-108).
- [x] AC11 — untaken/pending/taken/offline strip states + 409-refresh (TodayStatusPanel.svelte, TodayStatusPanel.test.ts:160-218).
- [x] AC12 — `awakeSince` from last completed sleep, falls back to start (today-view-model.ts:167-181, today-view-model.test.ts:119-193).

Verdict: Yes — no HIGH/MEDIUM findings; both LOW items are minor polish, not blockers.

## Re-review (2026-08-01)

- L1 · held — `--color-lavender-tint-border` deleted from `frontend/src/lib/styles/global.css:31-34`; the remaining `--color-lavender` (used at `frontend/src/lib/components/icons/VitaminDIcon.svelte:8`) and `--color-lavender-tint-bg` (used at `frontend/src/lib/components/TodayStatusPanel.svelte:169`) are both still referenced, and the group comment above them makes no claim about a border, so it stays accurate. No dead token remains.
- L2 · held — traced end-to-end: `logVitaminDWithRecovery` (`frontend/src/lib/vitamin-d.ts:38-57`) wraps both the initial post/refresh and the 409-recovery refresh in `try/catch` with no un-caught path, always resolving to a string; `handleVitaminDAction` (`frontend/src/routes/+page.svelte:272-284`) assigns that string straight to `vitaminDActionError` and unconditionally clears `vitaminDActionPending` on the next line, so the pending flag cannot latch even without `try/finally`. `vitaminDActionError` still flows into `TodayStatusPanel`'s `{#if vitaminDError}<p role="alert">` (unchanged from the prior review), so a failed post-conflict refresh now genuinely renders as a visible alert instead of vanishing. `refreshTodayAndTimeline` (`+page.svelte:95-119`) only mutates `today`/`eventsById` after its `Promise.all` resolves, so a failing recovery refresh leaves `today.vitaminD` at its last-known value rather than a corrupt partial state — the strip re-enables (untaken, tappable) with the error text alongside it, which is self-healing on retry. `vitamin-d.test.ts:117-124` ("surfaces the refresh failure...") is a real regression test for exactly this bug, not just a happy-path check; the other 4 new tests cover the success path, the 409-then-successful-refresh path, an ordinary post failure (no refresh attempted), and a success-path refresh failure. The extraction is a reasonable contract addition — it exists specifically to make the previously-untestable route orchestration unit-testable, is scoped narrowly (pure function, injected `post`/`refresh`), and is recorded in `plan.md`'s Amendments (2026-08-01 entry) with accurate reasoning.

No new findings.

Verdict: Yes — both LOW findings are fixed cleanly with no regressions and no new issues introduced.
