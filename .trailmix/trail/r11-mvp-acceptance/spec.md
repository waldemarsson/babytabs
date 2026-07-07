---
slug: r11-mvp-acceptance
title: R11 — Remove mock module + full MVP acceptance pass
created: 2026-07-06
updated: 2026-07-07
waypoint: discuss
status: approved
document: done
---

# R11 — Remove mock module + full MVP acceptance pass — spec

**Problem / why:** R1–R8 wired every log flow and Today/timeline read to real Postgres-backed
endpoints, but `frontend/src/lib/mock/state.svelte.ts` is still load-bearing: it holds the
reactive view-model for the Today page and two guard functions three log pages still call. R11
retires it completely and proves the app meets `mvp.md` §20/§22 end-to-end with zero mock state
left anywhere.

**In scope:**
- Delete `frontend/src/lib/mock/` entirely; zero remaining `from '$lib/mock'` / `mock.`
  references in `frontend/src/`.
- Replace the Today page's reactive view-model. Today currently derives its rendered state from
  `mock.today`, populated each refresh by `seedTodayFromServer(todayResponse, events, options)`
  (`routes/+page.svelte`). Reimplement that transform (`getToday`/`getEvents` responses →
  view-model: last sleep, last feed, diaper counts, timeline entries, etc.) as local reactive
  state owned by the Today page (or a small dedicated module it imports) — no shared mutable
  singleton.
- Extract a shared guard helper (e.g. `$lib/guard.ts`, exact name decided in `plan`) implementing
  the `getMe → needsOnboarding → getCurrentHousehold → redirect-or-return-baby` sequence Today's
  page already does inline. Wire `routes/log/sleep/+page.svelte`, `routes/log/feed/+page.svelte`,
  and `routes/log/feed/breastfeed/+page.svelte` — currently calling mock's
  `hasCompletedOnboarding()`/`getActiveBaby()` — onto it. Today's page itself may also switch to
  the shared helper (plan's call) or keep its inline version if switching risks behavior drift.
- Relocate every type currently defined only in `mock/state.svelte.ts`
  (`DiaperType`, `EventDetail`, `FeedDetail`, `TimelineEvent`, `BreastSide`, `BreastfeedSegment`,
  `ActiveBreastfeed`, `DiaperCounts`, `FinishBreastfeedResult`, and any `AvatarColor`/`Baby`/
  `Household`/`HouseholdMember` duplicates not already covered by `households.ts`) into a new
  `frontend/src/lib/types.ts`. Update every current importer (`format.ts`, `diapers.ts`,
  `routes/+page.svelte`, `routes/log/diaper/+page.svelte`, `routes/log/diaper/[eventId]/+page.svelte`,
  and any other importer found at implementation time) to pull from there instead.
- Full test suite green: `dotnet test` (5 backend projects: Domain, Domain.Tests,
  Infrastructure, Api, Api.IntegrationTests) + frontend `npm run check` / `lint` /
  `format:check` (no frontend unit/e2e runner exists yet — that's R12, out of scope here).
- Manual two-user browser acceptance pass, covering every `mvp.md` §20 bullet, run against real
  Postgres data after a full page reload / new browser session for at least one of the two
  users. Write the steps and results to `docs/r11-acceptance-checklist.md` (new file) so R12 has
  a ready script to port to Playwright later — this repo's R1 pass was undocumented and is
  called out in the roadmap as a gap this task should not repeat.

**Out of scope:**
- Any new backend endpoint or behavior change (R1–R8 already ship everything R11 verifies).
- R10 (dark mode / accessibility audit) and R12 (Playwright e2e suite) — separate roadmap tasks,
  no dependency either direction.
- Any UI/UX redesign — this task replaces the data layer under the existing screens, per the
  roadmap's fixed decisions, not the screens themselves.

**Chosen approach:** Straight migration off the mock singleton onto real per-page reactive state
plus a small number of purpose-built modules (`types.ts`, a guard helper), rather than keeping
any shared mutable store. Types get one new shared file (`$lib/types.ts`) rather than being
scattered per-domain, since several (e.g. `EventDetail`/`TimelineEvent`) are already
cross-domain and a single import source is simpler than deciding a "home" domain for each.
Guard logic gets extracted once and reused by all 4 pages that need it, rather than
copy-pasting Today's inline sequence three more times — R11 is the last chance to do this before
the mock module (and its de-facto single home for this logic) disappears.

**Constraints:**
- Keep existing screen UI/UX exactly as built — only the data layer changes (roadmap's
  "Fixed decisions").
- Household/baby scoping and auth checks already enforced server-side (R1–R8) — no client-side
  authorization logic to add here beyond the existing onboarding/active-baby guard.
- No `localStorage`-only state may remain anywhere in the app after this task.

**Acceptance criteria:**
- [ ] AC1: `rg "\\$lib/mock" frontend/src` and `rg "\\bmock\\." frontend/src` both return zero
      matches; `frontend/src/lib/mock/` no longer exists.
- [ ] AC2: Today page renders correctly (last sleep/feed/diaper, timeline, breast recommendation)
      using only local reactive state — no shared singleton — verified by a fresh page load and
      a background refresh (e.g. after logging an event) both updating the UI correctly.
- [ ] AC3: All 4 guarded pages (Today, log/sleep, log/feed, log/feed/breastfeed) redirect
      correctly for logged-out, not-onboarded, and no-baby-yet users, and load the correct baby
      otherwise — using one shared guard implementation.
- [ ] AC4: `dotnet test` green (all 5 projects); `npm run check`, `npm run lint`, `npm run
      format:check` all green.
- [ ] AC5: A live two-user browser session, after a full reload/new session, correctly answers
      every `mvp.md` §20 bullet (last sleep, sleep duration today, last feed, bottle-vs-breast,
      bottle ml today, next breast recommendation, last diaper time, diaper type, today's
      timeline, who logged each event) from real Postgres data — steps and results recorded in
      `docs/r11-acceptance-checklist.md`.
- [ ] AC6: `docs/backend-roadmap.md`'s R11 row updated to ✅ done (per the doc's own instruction
      to update only that table as tasks complete).

**Edge cases:**
- User with zero events yet (empty Today state) must render correctly off the new local state,
  not just the populated case.
- Network/transient fetch failure during Today refresh must not blank existing on-screen state
  (mirrors the current mock-backed page's behavior — preserve it in the replacement).
- A log page guard redirect must not race the Today page's own guard (e.g. back-button between
  screens after a redirect) — verify no redirect loop.

**Affected areas (current code):**
- `frontend/src/lib/mock/state.svelte.ts` — deleted entirely.
- `frontend/src/routes/+page.svelte` — Today page; replace `mock`/`seedTodayFromServer` usage
  with local reactive state.
- `frontend/src/routes/log/sleep/+page.svelte`, `log/feed/+page.svelte`,
  `log/feed/breastfeed/+page.svelte` — swap mock guard calls for the new shared helper.
- `frontend/src/lib/format.ts`, `frontend/src/lib/diapers.ts`,
  `frontend/src/routes/log/diaper/+page.svelte`,
  `frontend/src/routes/log/diaper/[eventId]/+page.svelte` — swap type imports to `$lib/types.ts`.
- `frontend/src/lib/types.ts` — new file, shared types relocated here.
- New guard helper module (name/location decided in `plan`).
- `docs/r11-acceptance-checklist.md` — new file, manual verification record.
- `docs/backend-roadmap.md` — status table update on completion.

**Open questions:**
- None
