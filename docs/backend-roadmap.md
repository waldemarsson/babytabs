# Backend MVP Roadmap — BabyTabs PWA

Ordered, self-contained tasks (**R1–R11**) that turn the current frontend prototype (Today
screen + all 4 log flows, currently backed only by `frontend/src/lib/mock/state.svelte.ts`,
which resets on reload and never touches the server) into the real product described in
[`docs/mvp.md`](./mvp.md). Each task is scoped to start its own planning/build session: say
**"start planning on R3"** (or any `Rn`) and that task's row below is the brief.

- **Source of truth for product scope/behavior:** [`docs/mvp.md`](./mvp.md) — section numbers
  are referenced per task below; re-read the referenced section before starting, don't rely on
  this summary alone.
- **Foundation already done:** [`docs/foundation-roadmap.md`](./foundation-roadmap.md) (T1–T11)
  — repo skeleton, .NET+SvelteKit single-container deploy, Postgres/Neon, Terraform, CI/CD, all
  shipped and verified. Auth (`backend/BabyTabs.Api/Auth/AuthEndpoints.cs` — magic-link
  request/verify/me/logout) is also real and working end-to-end. Nothing in this roadmap should
  touch foundation or auth except to build on top of them.
- **Starting point (current state after R1):** `backend/BabyTabs.Domain` has `Auth/` (User,
  MagicLinkToken) and `Households/` (Household, HouseholdMember, Baby, AvatarColor,
  HouseholdSnapshot, InviteCodeGenerator). The Household and Baby tables exist in Postgres. The
  frontend's household/baby onboarding screens (`/onboarding/**`) are wired to real endpoints
  via `$lib/households.ts` and `$lib/babies.ts`. The 4 quick-action log flows (sleep, feed,
  diaper, breastfeed) and the Today/timeline views are still backed by the mock module — those
  are the remaining R2–R6 targets.

## Fixed decisions (apply to every task)
- Keep the mock module's UI/UX exactly as built (`docs/mvp.md` §5–§10 shapes match what's
  already on screen) — these tasks replace the **data layer**, not the screens, unless a gate
  below says otherwise.
- One generic `events` table (`jsonb data` column) per `mvp.md` §11 — do not create per-type
  tables (`sleep_events`, `diaper_events`, etc.).
- Server-authoritative timestamps for Sleep and Breastfeeding (`mvp.md` §4.2, §12) — the
  frontend must never compute or send its own start/stop/switch timestamps; it only renders
  elapsed time from server timestamps.
- EF Core + Npgsql, migrations per change (matches existing `Auth` migrations pattern in
  `backend/BabyTabs.Infrastructure/Migrations/`).
- Each backend task **includes** wiring the corresponding frontend screens from
  `$lib/mock/state.svelte.ts` to real `fetch` calls (mirroring `frontend/src/lib/auth.ts`'s thin
  wrapper pattern) — a task isn't done until the UI is live against Postgres, not just until the
  endpoint exists.
- Household/baby scoping: every event/today/timeline endpoint requires an authenticated user who
  is a member of the household that owns the baby (401/403 otherwise) — no public data.

## Stable contracts (shared across tasks — keep these names/shapes)
- **Events table** (`mvp.md` §11.1): `id uuid pk, baby_id uuid, type text, start_time
  timestamptz, end_time timestamptz null, created_by_user_id uuid, created_at, updated_at,
  deleted_at timestamptz null, notes text null, data jsonb not null`. `type` ∈
  `{sleep, feed, diaper}`. Active event = `end_time is null` (only valid for `sleep` and
  `feed`/breast; bottle/diaper always write both timestamps equal, per §9.1/§11.3).
- **Diaper data shape** (`mvp.md` §10.2): `{ pee: bool, poop: bool, size:
  "small"|"large"|null }` — booleans for contents, with one size shared by all non-empty
  contents. New non-empty diapers require a size; empty diapers use `null`; legacy non-empty
  records with no size read as small.
- **Breastfeed data shape** (`mvp.md` §8.2, §8.5–§8.7): `{ feedType: "breast", recommendedStartSide?:
  "left"|"right"|null, segments: [{ side, startedAt, endedAt? }] }`. Switch = close current open
  segment + open new one, same event. Finish = close current open segment + set `end_time`.
- **Bottle data shape** (`mvp.md` §9.2): `{ feedType: "bottle", amountMl: number }`, instant
  event, `start_time == end_time`.
- **API routes** (`mvp.md` §15) — versioned under `/api/v1/*` per `foundation-roadmap.md`'s
  stable contract (the doc's `/api/...` examples are unversioned shorthand; apply the `v1`
  prefix that `AuthEndpoints` already uses).
- **Breast recommendation rule** (`mvp.md` §8.4) — already implemented correctly in
  `frontend/src/lib/mock/state.svelte.ts`; port the same logic server-side, don't reinvent it.

## Status

| Task | Status |
|------|--------|
| R1 — Household & Baby domain + onboarding wiring | ✅ done |
| R2 — Generic events table + Today/timeline read endpoints | ✅ done |
| R3 — Diaper endpoint + wire diaper flow | ✅ done |
| R4 — Bottle endpoint + wire bottle flow | ✅ done |
| R5 — Sleep start/stop + wire sleep flow | ✅ done |
| R6 — Breastfeed start/switch/finish + recommendation + wire breastfeed flow | ✅ done |
| R7 — Edit/delete events | ✅ done |
| R8 — "Who logged it" attribution in timeline/Today responses | ✅ done — timeline attribution shipped; Today summary cards out of scope (UI never showed attribution there) |
| R9 — PWA (manifest, service worker, install, icons) | ✅ done — manifest, app-shell SW (`babytabs-shell-v1`), icons (192/512/512-maskable), SW registered in `app.html`; see `docs/architecture.md` §8 for deploy and icon-regeneration notes |
| R10 — Dark mode & accessibility audit | ⬜ not started |
| R11 — Remove mock module + full MVP acceptance pass | ✅ done — `$lib/mock` deleted (types → `$lib/types.ts`, guard → `$lib/guard.ts`, Today view-model → `$lib/today-view-model.ts`); two-user live acceptance pass recorded in `docs/r11-acceptance-checklist.md` |
| R12 — Playwright e2e test suite (deferred from R1) | ⬜ not started |

Update this table (and nowhere else) as tasks complete — it's the persistent source of truth
for progress, survives devcontainer rebuilds and new sessions since it's committed to git.

## Task order & dependencies
```
R1 household/baby ──┬─> R2 events+today/timeline ─┬─> R3 diaper ───────┐
                     │                              ├─> R4 bottle ──────┤
                     │                              ├─> R5 sleep ───────┼─> R7 edit/delete
                     │                              └─> R6 breastfeed ──┘
                     └─────────────────────────────────> R8 invite/who-logged
R3,R4,R5,R6,R7,R8 ──────────────────────────────────────> R11 acceptance pass
R9 PWA and R10 a11y have no backend dependency — can run any time after R1 (need a working
household/baby to demo against), in parallel with R3–R8.
```
R1 is the only hard blocker for everything else. R3–R6 (the four log-flow verticals) are
independent of each other and can be done in any order or in parallel sessions.

---

## Tasks

### R1 — Household & Baby domain + onboarding wiring · depends: none
**Goal:** real household/baby data replaces the onboarding mock.
**Reference:** `mvp.md` §5.1 (Baby Profile, Household Sharing), §15.1.
**Deliverable:**
- EF entities + migration: `Household` (id, name, created_at), `HouseholdMember` (household_id,
  user_id, role, joined_at), `Baby` (id, household_id, name, birth_date, avatar_color,
  created_at).
- Endpoints: `POST /api/v1/households`, `GET /api/v1/households/current`, `POST
  /api/v1/households/invite` (generate a joinable code/link), `POST /api/v1/households/join`,
  `POST /api/v1/babies`, `GET /api/v1/babies/{babyId}`.
- Frontend: replace `createHousehold`, `joinHousehold`, `addBaby`,
  `hasCompletedOnboarding`/`getActiveBaby` mock calls in `routes/onboarding/**` and root layout
  guard with real `fetch` calls (new `$lib/households.ts` / `$lib/babies.ts`, mirroring
  `$lib/auth.ts`'s pattern).
**Gate:** fresh signup → create household → add baby → land on Today, backed by Postgres rows
(verify via `psql` or a repo query), survives a page reload (no more localStorage-less
in-memory reset). `dotnet test` + `npm run check`/`lint`/`format:check` green.

### R2 — Generic events table + Today/timeline read endpoints · depends: R1
**Goal:** the event log exists and Today/timeline can read from it (writing comes in R3–R6).
**Reference:** `mvp.md` §11 (Event Model), §13 (Today Screen), §16 (Summary Calculations).
**Deliverable:**
- EF entity + migration for the `events` table per the Stable Contracts shape above.
- `GET /api/v1/babies/{babyId}/today` — computes last sleep, last feed (bottle or breastfeed,
  completed or active), suggested next breast, last diaper, per §16.1–§16.3.
- `GET /api/v1/babies/{babyId}/events?date=YYYY-MM-DD` — reverse-chronological timeline for a
  day, per §13.2 example.
- Frontend: Today screen and timeline read from these endpoints instead of `mock.today`/
  `mock.events`; quick-action buttons can stay wired to mock writes for now (R3–R6 replace those
  one at a time) — note clearly in code/PR which parts are still mock-backed mid-migration.
**Gate:** Today screen renders real (empty-state) data for a brand-new baby with zero events;
manually inserted rows (via a seed script or direct SQL) show up correctly in both endpoints'
responses, matching the display rules in §16.

### R3 — Diaper endpoint + wire diaper flow · depends: R2
**Goal:** diaper logging is real.
**Reference:** `mvp.md` §10, §15.6, §16.4 (diaper summary).
**Deliverable:** `POST /api/v1/babies/{babyId}/diapers` (payload `{ pee, poop, size, changedAt?,
notes? }`, defaults `changedAt` to server now). `size` is required for non-empty diapers and is
`null` for empty diapers. Add diaper counts (total/pee/poop/empty) to the Today response. Wire
`routes/log/diaper/+page.svelte` off `logDiaper()` mock call onto the real endpoint; wire Today's
diaper summary card off the real counts.
**Gate:** logging all seven small/large pee, poop, and both outcomes plus empty from the UI
persists to Postgres, appears correctly in timeline and diaper summary after reload; `npm run check`/`lint`/`format:check` +
`dotnet test` green.

### R4 — Bottle endpoint + wire bottle flow · depends: R2
**Goal:** bottle logging is real.
**Reference:** `mvp.md` §9, §15.5.
**Deliverable:** `POST /api/v1/babies/{babyId}/feeds/bottle` (payload `{ amountMl, fedAt?,
notes? }`). Wire `routes/log/feed/bottle/+page.svelte` off `logBottle()` mock call onto the real
endpoint; ensure Today's "last feed" picks up bottle events per §16.2.
**Gate:** logging a bottle amount (preset or custom) from the UI persists, shows correctly in
timeline (`15:42 Bottle 90 ml`) and as last-feed on Today after reload.

### R5 — Sleep start/stop + wire sleep flow · depends: R2
**Goal:** sleep timer is server-authoritative.
**Reference:** `mvp.md` §6, §12, §15.3.
**Deliverable:** `POST /api/v1/babies/{babyId}/sleep/start` (creates open sleep event, rejects
if one is already active — only one active sleep per baby per §6), `POST
/api/v1/events/{eventId}/sleep/stop` (sets `end_time`). Wire `routes/log/sleep/+page.svelte` and
Today's Start/Stop sleep quick action off `startSleep()`/`stopSleep()` mock calls onto real
endpoints; the active-sleep elapsed-time display must compute from the server's `start_time`,
not a client-stored timestamp (§4.2/§12.1).
**Gate:** starting sleep on one device/session and reloading (or checking from a second
browser/session) still shows the correct elapsed time computed from the server timestamp;
stopping closes it correctly; second concurrent "start sleep" is rejected while one is active.

### R6 — Breastfeed start/switch/finish + recommendation + wire breastfeed flow · depends: R2
**Goal:** breastfeeding sessions and the breast recommendation are real.
**Reference:** `mvp.md` §8, §12, §15.4.
**Deliverable:** `GET /api/v1/babies/{babyId}/feeds/breast/recommendation` (port the existing
mock logic — §8.4 rule — server-side, using only completed sessions), `POST
/api/v1/babies/{babyId}/feeds/breast/start` (payload `{ side }`, creates open feed event with
one open segment), `POST /api/v1/events/{eventId}/feeds/breast/switch` (closes current segment,
opens new one for the other side), `POST /api/v1/events/{eventId}/feeds/breast/finish` (closes
current segment, sets `end_time`). Wire `routes/log/feed/+page.svelte` (picker, auto-redirect if
active) and `routes/log/feed/breastfeed/+page.svelte` off the mock calls onto these endpoints;
Today's suggested-next-breast card reads from the recommendation endpoint.
**Gate:** starting on the suggested side, switching, and finishing all persist correctly with
segment-level start/end timestamps in Postgres; the recommendation endpoint returns the correct
side per the §8.4 examples (including the "no previous session → null" and "tie → opposite of
last start" cases) against seeded data; live timer in the active screen still renders smoothly
computed from server timestamps.

### R7 — Edit/delete events · depends: R3, R4, R5, R6
**Goal:** basic event correction, per §14.
**Reference:** `mvp.md` §14, §15.7.
**Deliverable:** `PATCH /api/v1/events/{eventId}` (time, bottle amount, diaper booleans, notes —
soft validation per event type), `DELETE /api/v1/events/{eventId}` (soft delete via
`deleted_at`, excluded from all reads). For breastfeeding, per §14's fallback, delete+recreate is
the supported path — breastfeed events are delete-only (no edit form). Minimal UI: long-press
(500 ms) on a timeline row reveals a confirm/cancel delete affordance; tapping a diaper, bottle,
or sleep row opens a type-specific prefilled edit form (`log/diaper/[eventId]`,
`log/feed/[eventId]`, `log/sleep/[eventId]`).
**Gate:** deleting a timeline entry removes it from Today/timeline immediately and doesn't
resurface after reload; deleted events are excluded from diaper counts, last-feed, last-sleep,
and breast recommendation calculations; editing an event updates the relevant Today summary
fields immediately without a manual reload.

**Status:** fully shipped, and since extended past this deliverable's breastfeed fallback.
`DELETE` (soft-delete, 204/404/403) and `PATCH` (edits `startTime`/`endTime` for sleep, `amountMl`
for bottle, `pee`/`poop` for diaper, `segments` for breastfeed, `notes` for all — validates legal
fields per event type, 422 for illegal fields, sets `UpdatedAt` on every write) both live.
Frontend has per-type edit pages for diaper/bottle/sleep/breastfeed reached by tapping a timeline
row.

Breastfeed editing landed later than the rest and works differently: the segment list is the only
editing surface, and the event's `StartTime`/`EndTime` are re-derived from its first and last
segment rather than being editable in their own right (`startTime`/`endTime` stay rejected for
every feed). See architecture.md's "Breastfeed timing is edited through segments" for why, and for
the validation rules a replacement list must satisfy.

### R8 — "Who logged it" attribution in timeline/Today responses · depends: R1, R2
**Goal:** show who logged each event in shared household timelines, per §20.
**Reference:** `mvp.md` §5.1 (Household Sharing), §20 (Acceptance: "Who logged each event?").
**Deliverable:** add `created_by_user_id` → display-name resolution in Today/timeline responses
(e.g. "Pee · logged by Anna"), and surface that attribution in the timeline UI for each event.
**Gate:** shared-household timeline entries render the correct logger attribution for two separate
members after both have added events.

### R9 — PWA (manifest, service worker, install, icons) · depends: R1 (needs a real app to install)
**Goal:** installable app shell, per §17.2.
**Reference:** `mvp.md` §17.2, §1 ("mobile-first PWA"), §4.1.
**Deliverable:** `frontend/static/manifest.json` (name, short_name, icons, theme_color matching
existing `#15171a`, background_color, display: standalone, start_url), an icon set (at least
192px/512px, maskable variant), manifest `<link>` + apple touch icon tags in `app.html`, and a
minimal service worker (app-shell caching is enough — no offline data sync per §12.3/§17.2's "do
not build advanced offline sync").
**Gate:** Chrome/Edge "Install app" prompt/menu item appears for the deployed site; installed app
opens standalone (no browser chrome); Lighthouse PWA checklist's installability checks pass.

### R10 — Dark mode & accessibility audit · depends: none (do any time; ideally after R1)
**Goal:** verify/close gaps against §17.4.
**Reference:** `mvp.md` §17.4 (large tap targets, contrast, text labels not icons-only,
keyboard-accessible forms, screen-reader-friendly buttons, dark mode).
**Deliverable:** audit existing screens (Today + all 4 log flows + onboarding) against each
§17.4 bullet; fix gaps found — e.g. icon-only buttons need accessible text labels/`aria-label`,
verify color contrast ratios, verify all interactive elements are reachable/operable via
keyboard, confirm dark mode is either the only theme or properly toggled (current app appears
dark-only via `theme-color`; confirm this satisfies "dark mode" or add a light theme/toggle if
required).
**Gate:** manual keyboard-only pass through onboarding + all 4 log flows succeeds; automated
check (e.g. axe or Lighthouse accessibility score) shows no critical violations.

### R11 — Remove mock module + full MVP acceptance pass · depends: R3, R4, R5, R6, R7, R8
**Goal:** confirm the product actually meets `mvp.md` §20 with zero mock/localStorage-only state
left in the app.
**Reference:** `mvp.md` §20 (Acceptance Criteria), §22 (Final MVP Definition).
**Deliverable:** delete `frontend/src/lib/mock/` entirely (or whatever's left of it) once every
consumer has been migrated to real endpoints; grep the frontend for any remaining `from '$lib/mock` /
`mock.` reference and confirm zero. Run the full backend+frontend test suite. Re-run (or write, if
gone) an end-to-end browser pass — per the earlier quick-action-flows verification approach — but
this time covering all §20 acceptance bullets with two real household members across two sessions.
**Gate:** `dotnet test`, `npm run lint`/`format:check`/`check` all green; zero references to
`$lib/mock` remain; a live two-user browser session can answer every §20 bullet correctly from
real Postgres data after a full page reload / new session.

### R12 — Playwright e2e test suite · depends: R1
**Goal:** repo-committed browser regression coverage instead of ad-hoc scratch scripts per feature.
**Reference:** deferred from R1 discussion — R1's live two-user onboarding verification (login →
create/join household → shared Today) was done with a throwaway script, not saved to the repo.
**Deliverable:** add `@playwright/test` to `frontend/`, a CI-friendly config (headless, runs against
the built SPA + local Postgres), and port the two-user onboarding flow (login, create household, add
baby, invite code, join via code, shared Today, reload persistence) as the first committed spec.
Document how to run it locally (README or `frontend/README.md`).
**Gate:** `npx playwright test` passes locally and the spec is checked into `frontend/e2e/` (or
equivalent), covering at minimum the R1 two-user onboarding path.
