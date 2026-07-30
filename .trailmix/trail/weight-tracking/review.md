---
slug: weight-tracking
waypoint: review
status: approved
updated: 2026-07-30
findings: M1:fixed M2:fixed M3:wont-fix L1:fixed
---
Strengths: The containment work (spec's core ask) is executed exactly as specified — `EventTypeSets.cs` partitions every `EventType` into `TimelineKinds`/`HiddenFromTimelineKinds` backed by an array (SQL `IN`-translatable), `EventTypeSetsTests.cs` covers non-empty/non-overlapping/exhaustive in three separate assertions with actionable messages, `FindIllegalField`'s default now throws (`EfEventService.cs:940-941`) with a `Weight` arm added and all four kinds' legal-field sets verified correct in both directions, and `WeightEndpointsTests.cs`/`EventServiceTests.cs` cover every AC1–AC12 behavior including the AC7/AC8 regressions with a byte-identical `/today` assertion. `weight-chart.ts`'s axis math checks out by hand against all 7 T5 cases (verified below). Status codes, household scoping, and antiforgery match the codebase exactly. `SavedConfirmation.svelte`'s `backLabel` addition is a clean, backward-compatible optional prop.

HIGH:
- (none found)

MEDIUM:
- M1 · `frontend/src/routes/growth/weight/+page.svelte:35-37` and `[weightId]/+page.svelte:52-53` · `canSave` only checks `parsedGrams > 0`, not integer-ness → a user typing `3400.5` passes client validation and is POSTed as a JSON decimal; ASP.NET Core's model binder rejects a non-integral number for `int Grams` before the request reaches domain validation, so the friendly "grams must be between 200 and 30000" 422 never fires — `parseErrorMessage`'s fallback (`frontend/src/lib/auth.ts:41`) instead shows the generic "Request failed (400)." This is the one path where "no floating-point weight anywhere in the stack" isn't actually guarded → add `Number.isInteger(parsedGrams)` to `canSave` (or reject non-integer input inline).
- M2 · `backend/BabyTabs.Infrastructure/Events/EfEventService.cs:422-437` · `EditEventAsync`'s weight branch always revalidates `effectiveMeasuredOn` (falling back to the *unchanged* current date) against the caller's *current* `baby.BirthDate`, even when only `grams` was supplied → once a birth date is edited later (spec's own edge case), any weight logged before the new birth date becomes permanently un-editable for any field — including a pure grams-typo fix — because the unchanged date now fails the birth-date check; deleting and re-logging at the same date fails the same check on the write path. This is plan-compliant by T3's literal instruction ("both validate on the same rules as the write path") but contradicts the spec's "existing rows are left alone" edge case, and no test exercises editing (vs. re-logging) an old-dated weight after a birth-date change → either skip the measuredOn/birth-date check when `measuredOn` wasn't supplied in the edit, or flag this tension explicitly as an accepted trade-off at the next checkpoint.
- M3 · `frontend/src/routes/growth/`, T6/T7 gates · No browser runtime was available to execute the "app runs and these states render/work" gates → AC13 (icon → `/growth`), AC14/AC17/AC18 (chart/empty-state/single-dot rendering), AC21 (row → edit, save updates chart+list), and all of T7's flows (AC16 past-date placement, date input bounded to `[birthDate, today]`, server-message surfacing, delete-last-returns-to-empty) are unverified by execution and need a human click-through before this ships.

LOW:
- L1 · `frontend/src/lib/components/WeightChart.svelte:66` · `{#each scale.points as point (point.measuredOn + point.grams)}` keys on date+grams → two weights logged on the same date with identical grams (duplicate entry, or an unchanged re-weigh) collide on the same Svelte key → key on the weight's `id` instead (thread it through `ChartPoint`).

Spec compliance:
- [x] AC1 — `LogWeightAsync` persists `EventType.Weight`, `{"grams":N}`, UTC-midnight `StartTime`, null `EndTime` (`EfEventService.cs:180-219`, tested).
- [x] AC2 — `GetWeightsAsync` orders by `StartTime, CreatedAt, Id` (tested with explicit tie-break fixture).
- [x] AC3 — 404/403 tested on both POST and GET.
- [x] AC4 — 200/30000 boundaries accepted, 199/30001 rejected naming `grams`.
- [x] AC5 — future and pre-birth-date rejected naming `measuredOn`; birth date and today both accepted.
- [x] AC6 — PATCH/DELETE tested end to end.
- [x] AC7 — regression test asserts single non-weight event, no throw.
- [x] AC8 — byte-identical `/today` assertion.
- [x] AC9 — allowlist `Contains` query (`EfEventService.cs:96`).
- [x] AC10 — all five illegal fields tested at both service and HTTP layers.
- [x] AC11 — exhaustiveness test with actionable message.
- [x] AC12 — default throw, existing three kinds behavior-neutral (diff shows only additive arms).
- [ ] AC13 — code present (`+page.svelte` header icon), unverified by execution (M3).
- [ ] AC14 — `buildChartScale` verified by hand; rendering unverified by execution (M3).
- [x] AC15 — no time anywhere (`WeightRecord`/`formatBirthDate`/axis labels all date-only); stable-sort list order matches newest-date-first/oldest-added-first.
- [ ] AC16 — logic present, unverified by execution (M3).
- [ ] AC17 — empty-state code present, unverified by execution (M3).
- [ ] AC18 — `polylinePoints` guards `length > 1`; unverified by execution (M3).
- [ ] AC21 — row→edit wiring present, unverified by execution (M3).

Verdict: With fixes — the containment (this trail's actual hard problem) is correctly and thoroughly implemented and tested; M1/M2 are real but narrow gaps worth a decision before shipping, and M3's execution gap must be closed with a manual click-through of the listed ACs before merge.

## Re-review (2026-07-30)

- M1 · held — `Number.isInteger(parsedGrams)` added to `canSave` in both `frontend/src/routes/growth/weight/+page.svelte:36-41` and `.../weight/[weightId]/+page.svelte:53-58`. Verified: empty field → `parsedGrams` is `null` → `canSave` false (button simply disabled, not "trapped" — same UX as before for empty input). Non-integer (`"3400.5"`) → blocked, matches spec's "no floating-point weight anywhere in the stack." Trailing-dot input (`"3400."`) still parses to the integer `3400` via `Number()`, so normal mid-typing isn't falsely blocked. Edit screen's prefill (`weight/[weightId]/+page.svelte:43-46`) sources `initialGrams` from the backend's `Weight.grams`, which is always an already-validated integer, so `canSave` is satisfied on load as before — no regression to the prefill path.
- M2 · held — `EfEventService.cs:431` now gates the birth-date/future-date check behind `if (measuredOn.HasValue)`; the boundary check at `:426-429` still runs unconditionally off `effectiveGrams` (falls back to `currentData.Grams` when `grams` isn't supplied), so grams validation is unaffected. Write path (`LogWeightAsync`, `:180-219`) is untouched — still validates `measuredOn` unconditionally against the current birth date, matching the plan amendment. New test at `EventServiceTests.cs:2235-2263` genuinely asserts both halves: a grams-only edit (`measuredOn: null`) on a weight now pre-dating a moved birth date succeeds and updates `Grams`; a follow-up edit that *explicitly* supplies a pre-birth-date `measuredOn` is rejected naming `measuredOn`. This is not vacuous — reverting the guard (always computing `effectiveMeasuredOn` from the unchanged `StartTime`) would fail the first assertion (the grams-only edit would now hit the birth-date check via the stale date), while the second assertion's outcome is unaffected by the fix either way — so the test does discriminate old vs. new behavior on the half that matters. No other caller of the changed branch found; other weight-edit tests (`:2066-2232`, `WeightEndpointsTests.cs:151,189`) all supply `measuredOn` explicitly or don't move the birth date, so none conflict with the narrowed guard.
- L1 · held — `ChartPoint.id: string` (`weight-chart.ts:9-15`) is populated at the sole construction site (`:64`, `id: weight.id`), sourced from the backend's per-event GUID, so two same-date/same-grams readings now get distinct keys. `WeightChart.svelte:66` keys `{#each scale.points as point (point.id)}` — correctly unique now. Only two files reference `ChartPoint`/`buildChartScale` (`weight-chart.ts`, `WeightChart.svelte`); no other consumer exists to break. Rendering/accessibility (`role="img"`, `aria-label`, gridlines, x-ticks, polyline gating on `length > 1`) is unchanged by this fix.

No new defects introduced by these three fixes.

Verdict: Yes — M1, M2, and L1 are all genuinely fixed with no regressions found in the touched code; M3 remains out of scope per the human's wont-fix decision.
