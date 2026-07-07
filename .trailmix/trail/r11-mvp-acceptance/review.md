---
slug: r11-mvp-acceptance
waypoint: review
status: approved
updated: 2026-07-07
---

Strengths: clean, verbatim data-layer migration — `types.ts`/`guard.ts`/`today-view-model.ts` each do exactly one job with no scope creep; `guard.ts` is a faithful, well-commented lift of Today's original 4-step sequence and now correctly separates "no household" (`/onboarding/household`) from "zero babies" (`/onboarding/baby`) for the 3 log pages that previously conflated them; `today-view-model.ts`'s `toFeedDetail`/`toEventDetail` are a byte-for-byte port of the old `seedTodayFromServer` mapping; `mock/state.svelte.ts` is fully deleted with zero remaining code references (only two harmless historical comments mention "mock"); `docs/r11-acceptance-checklist.md` is a genuinely thorough, real-Postgres, two-context/re-auth walkthrough that hits every `mvp.md` §20 bullet with concrete evidence; `npm run check`, `lint`, and `format:check` all pass clean; `docs/backend-roadmap.md` diff touches only the R11 row as required.

HIGH: none

MEDIUM:
- M1 · frontend/src/routes/log/sleep/+page.svelte:28, log/feed/+page.svelte:18, log/feed/breastfeed/+page.svelte:36 · `requireOnboardedBaby().then(async (result) => { ...; const today = await getToday(result.id); ... })` has no `.catch()` on the outer promise and no try/catch around `getToday()` → a transient network/server failure on these 3 pages' initial load is now an unhandled promise rejection: `status` never leaves `'loading'`, so the page renders nothing forever with no redirect and no error message, whereas the pre-refactor inline sequence's `.catch(() => goto('/login'))` covered this exact `getToday()` call too → wrap the post-guard `getToday()` call in try/catch (mirroring Today's own `refreshTodayAndTimeline().catch(...)` pattern) or chain `.catch()` on the outer promise. **[fixed]** try/catch added to all 3 pages, redirecting to `/login` on failure; verified live via injected fetch failure (Playwright route abort) — all 3 redirect correctly, fault-free control runs unaffected.

LOW:
- L1 · frontend/src/routes/+page.svelte:72 · comment still reads "leave existing mock state as-is" after the mock module's removal → now misleading/stale since `today` is real page-local `$state`, not mock state → reword to "leave existing state as-is". **[fixed]**
- L2 · frontend/src/lib/i18n/state.svelte.ts:2 · comment references "same pattern as mock/state.svelte.ts", a file this trail deletes → dangling reference to a file that no longer exists → update or drop the comparison. **[fixed]** reworded to describe the pattern generically without naming the deleted file.
- L3 · plan's T3 gate calls for a manual "simulated network failure (devtools offline toggle) leaving prior state on screen" browser check → unlike T5's walkthrough, no artifact in the repo records this having been performed for Today's refresh path → the code (outer `.catch(() => {})` around `refreshTodayAndTimeline()`) reads correct on inspection, but consider a one-line note in the checklist doc (or a follow-up Playwright case in R12) so this specific gate has recorded evidence like the rest of T5's AC5 pass does. **[fixed]** performed live against the dev stack and recorded in `docs/r11-acceptance-checklist.md`: injected failures on both Today's initial load (falls back to empty state, no error) and a mid-session refresh during an active sleep (prior hero state stays on screen with a visible error), plus the 3 log pages' redirect behavior.

Spec compliance:
- [x] AC1 — `rg "\$lib/mock"` / `rg "\bmock\."` against `frontend/src` return no code hits (one harmless comment only); `frontend/src/lib/mock/` deleted.
- [x] AC2 — Today renders from page-local `$state` built by `buildTodayViewModel()`; empty state (`emptyToday()`) and post-log-event refresh both verified in the checklist walkthrough; existing "preserve state on fetch failure" behavior intact via the outer `.catch(() => {})`.
- [~] AC3 — all 4 pages share one `requireOnboardedBaby()` implementation and the checklist confirms correct redirects/happy-path/no-loop behavior; see M1 for a real (if narrow) error-handling gap introduced in 3 of the 4 pages' post-guard fetch.
- [x] AC4 — frontend `check`/`lint`/`format:check` verified green in this review; backend `dotnet test` could not be independently re-verified in this sandbox (no Postgres available for `BabyTabs.Api.IntegrationTests`), but no backend files are touched by this diff so the risk introduced by this trail specifically is effectively zero.
- [x] AC5 — `docs/r11-acceptance-checklist.md` is a real two-account, real-Postgres, reload + brand-new-session walkthrough covering all 10 `mvp.md` §20 bullets with concrete on-screen evidence.
- [x] AC6 — `docs/backend-roadmap.md` diff is exactly the R11 row.

Verdict: Ready to proceed — all 4 findings (M1, L1, L2, L3) fixed and independently reverified (`npm run check`/`lint`/`format:check` clean; M1 and L3 confirmed live against the dev stack with injected fetch failures).
