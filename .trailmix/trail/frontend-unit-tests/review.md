---
slug: frontend-unit-tests
waypoint: review
status: approved
updated: 2026-07-30
findings: M1:fixed M2 L1:fixed L2:fixed L3:fixed L4:fixed
---
Strengths: the TZ pin is *verified*, not assumed — `vite.config.ts:47` sets `env.TZ` and the suite
was re-run under ambient `Pacific/Auckland` and `UTC`, which is the only thing that proves
`format.test.ts:66`'s `'14:05'` isn't passing by machine accident. Cache isolation is likewise
proven rather than asserted: `auth.test.ts:42` and `households.test.ts:29` drain the module
singletons in `beforeEach`, and `--sequence.shuffle` across four seeds confirms it.
`auth.test.ts:201` ("leaves the response body readable after the antiforgery sniff") is the sharp
one — it pins the `res.clone()` in `auth.ts:93` that a refactor would silently break, costing every
error message in the app. `weight-chart.test.ts` correctly asserts domain *rules* (never
zero-anchored, ≥200 g span, ≤6 ticks) instead of pixel values, so it won't churn on interpolation
refactors. Production code is untouched.

HIGH:
- none.

MEDIUM:
- M1 · `src/lib/today-view-model.ts:69-77` · `toEventDetail`'s `breastfeed` and `diaper` branches
  are never executed — coverage reports lines 70-77 uncovered. Every `kind: 'breastfeed'` in
  `today-view-model.test.ts` (lines 122, 137, 149, 177) exercises `toFeedDetail` on the *lastFeed*
  path, not the *timeline* path; the timeline tests only build sleep and bottle details. This is a
  field-by-field remap (`durationMinutes`/`leftMinutes`/`rightMinutes`), exactly the shape where a
  dropped or transposed field ships silently and renders "18 min · L0/R0". → Add two timeline
  cases to `today-view-model.test.ts`'s `timeline events` block: one breastfeed event asserting all
  three minute fields survive, one diaper asserting `diaperType` does.
- M2 · `src/lib/i18n/state.test.ts:67-80` · Both tests in the `initial locale` block are
  tautological. `'en'` is simultaneously the only registered locale and the fallback, so
  `expect(state.getLocale()).toBe('en')` passes whether `loadInitialLocale()` reads localStorage,
  ignores it, or doesn't exist. They cannot fail, yet they carry the cost of `vi.resetModules()`
  plus a dynamic import, which reads as meaningful coverage of the `isLocale` guard at
  `state.svelte.ts:23` and isn't. → Either delete the block and note the guard as untestable until
  a second locale exists, or keep one test with a comment stating plainly that it is a smoke test
  for the import path, not for the fallback logic.

LOW:
- L1 · `src/lib/format.test.ts:199` · The ongoing-event shape is covered for a running sleep but
  not a running breastfeed. Same branch in `formatEventTime` (`detail.kind` not bottle/diaper,
  `endedAt` null), so the risk is near zero — noted only because the spec's edge-case list names
  "running sleep/breastfeed" as a pair.
- L2 · `src/lib/today-view-model.test.ts:18` · The `bottleEvent()` helper is used to construct
  *sleep* events at lines 212 and 224 (`bottleEvent({ type: 'sleep', detail: {kind:'sleep'…} })`),
  which reads as a copy-paste slip even though it's deliberate. → Rename to `event()`, matching the
  equivalent helper in `format.test.ts:181`.
- L3 · `src/lib/i18n/state.test.ts` · Filename doesn't mirror its module: every other test is
  `<module>.test.ts` against `<module>.ts`, but this one is `state.test.ts` against
  `state.svelte.ts`. Harmless (the `src/**/*.test.ts` glob catches it) but inconsistent.
- L4 · `spec-plan.md` · The spec claims "the cache-invalidation side effects they trigger are
  tested directly in `auth.ts` and `households.ts`" as justification for excluding the fetch
  wrappers. What is actually tested is that `invalidateMeCache()`/`invalidateHouseholdCache()`
  work when called — not that `logout`/`createHousehold`/`addBaby` call them. The exclusion is
  still the right call; the spec's wording overstates what replaced it.

Spec compliance:
- [x] AC1 — `npm test` runs once; failing probe exited 1, green suite exited 0.
- [x] AC2 — `npx vitest --watch` reached `PASS Waiting for file changes...`.
- [x] AC3 — `test:coverage` exits 0 and reports; no threshold in `vite.config.ts`, no coverage
      step in `ci.yml`.
- [ ] AC4 — partially met. The step exists at `ci.yml:71-77` in the right position, and the
      non-zero exit on failure is proven locally, but **CI has not run** — nothing is pushed. Not
      verifiable from this working tree.
- [ ] AC5 — partially met. All nine modules carry tests, but `today-view-model`'s stated behavior
      ("timeline mapping") is only covered for two of four event kinds. See M1.
- [x] AC6 — `lint`, `format:check`, `check`, `build` all exit 0 with test files present.
- [x] AC7 — suite passes under ambient `Pacific/Auckland` and `UTC`.
- [x] AC8 — `npm ls vite` → single `vite@8.1.3`, deduped.

Verdict: With fixes — M1 leaves a silent-failure branch in a field-remapping function that the
spec claims is covered; M2 is a test that cannot fail. Neither blocks the runner, the CI wiring,
or the other eight modules, all of which are sound.

## Re-review (2026-07-30)
- M1 · held — `today-view-model.test.ts:234-276` adds three timeline detail cases (breastfeed,
  diaper, sleep), each asserting the whole mapped `detail` object with `toEqual`, so a transposed
  or dropped field fails rather than passing narrowly. `today-view-model.ts` is now 18/18
  statements (was 16/18); lines 70-77 are covered.
- M2 · open — not selected for this round. The tautological `initial locale` block at
  `state.svelte.test.ts:67-80` stands as reviewed; it still cannot fail.
- L1 · held — `format.test.ts:203` covers the running-breastfeed shape, and the neighboring sleep
  case was renamed to say which kind it exercises.
- L2 · held — helper renamed `bottleEvent` → `event` throughout `today-view-model.test.ts`,
  matching `format.test.ts`.
- L3 · held — file renamed `i18n/state.test.ts` → `i18n/state.svelte.test.ts`, mirroring its
  module. Still matched by the `src/**/*.test.ts` glob (suite count rose 134 → 138, so it is
  still collected).
- L4 · held — `spec-plan.md`'s exclusion rationale now states plainly that the invalidators are
  tested but the mutators' calls to them are not.
- No new findings. Gates re-run fresh: `npm test` → 138/138; `check`/`lint`/`format:check`/`build`
  → exit 0 each; `--sequence.shuffle` → 138/138, so the renamed file and new cases introduce no
  order dependency.

Verdict: Yes — every selected finding held, coverage of the flagged branch is confirmed closed,
and no regression surfaced. M2 remains open by decision, not oversight; AC4 still awaits a real
CI run.
