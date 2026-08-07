# R11 — Two-user MVP acceptance checklist

Manual verification record for the completed R11 scope — a live, two-account, one-household
walkthrough of the MVP acceptance criteria against the real dev stack (.NET backend serving the
built SPA), with a full page reload and a brand-new browser session
(fresh cookie jar, re-authenticated) for at least one user. This is the "ready script for R12 to
port to Playwright" the R11 spec asked for — R1's equivalent pass was undocumented, which the
roadmap calls out as a gap this task should not repeat.

> Historical note: This acceptance record predates the SQLite migration and the move off Cloud
> Run; its Postgres commands, `scripts/smoke.sh` invocation (the script has since been removed),
> and evidence reflect the environment at the time of verification, not the current one.

## Environment

- `npm --prefix frontend run build` (emits static SPA into `backend/BabyTabs.Api/wwwroot`), then
  `docker compose up -d` (Postgres 16 + `dotnet run` backend, per `docker-compose.yml`).
- Smoke-checked via `scripts/smoke.sh http://localhost:8080` → `200` on
  `/api/v1/health/ready`.
- Driven by a real headless Chromium (Playwright, `mcr.microsoft.com/playwright:v1.55.0-noble`
  Docker image, `--network host` so it can reach the compose stack on `localhost:8080`) — not a
  simulated/mocked HTTP client. Two separate `BrowserContext`s (independent cookie jars) stand in
  for "two accounts, two devices"; one context is closed and replaced with a brand-new one
  mid-walkthrough to force a real re-authentication against Postgres, not client memory.
- Two freshly-created accounts per run (timestamped emails), magic-link auth (the dev-mode
  response inlines the link — `t().auth.checkEmail.devNoticePrefix` — since real email sending is
  out of MVP scope; the walkthrough clicks that link exactly as a user would tap it from their
  inbox).

## Walkthrough steps

1. **Alice (User A) signs up and creates a household.** `/login` → request magic link → click the
   dev-mode link → `/onboarding` (name: "Alice") → `/onboarding/household` → "Create a new
   household" → `/onboarding/baby` (name: "Elsa") → `/onboarding/invite` (invite code captured) →
   "Skip for now" → lands on Today, empty state.
2. **Alice logs one of each event type:** Diaper (Pee) → Bottle (90 ml) → Sleep (start, wait, stop)
   → Breastfeed (start Left, switch to Right, finish). Each flow's guard
   (`requireOnboardedBaby()`) resolves Alice's baby correctly with no redirect at every step.
3. **Alice's Today** dumped (same session, no reload) — last feed/diaper cards, diaper summary,
   breast recommendation banner, and 4-row timeline all checked.
4. **Bob (User B) signs up in a separate browser context**, joins the same household via Alice's
   invite code (`/onboarding/join`), and lands directly on Today (household already has a baby) —
   **immediately sees all 4 of Alice's events** without ever having logged in before, proving the
   data is Postgres-backed, not per-browser mock state.
5. **Bob logs one more event** (Diaper: Poop), for cross-user attribution.
6. **Alice's page is fully reloaded** (`page.reload()`, same context) — Today re-fetches from
   scratch and now shows Bob's diaper too (5-row timeline, updated diaper counts).
7. **Bob's browser context is closed and a brand-new one opened** (fresh cookies) — Bob requests a
   new magic link for the same email, clicks it, and lands back on Today with the exact same data
   Alice's reloaded page shows (verified below) — proving persistence survives a genuinely new
   browser session, not just a soft reload.

## §20 bullets — actual results (from the final, reloaded/re-authenticated state)

| # | Question | Answer on screen | Evidence |
|---|---|---|---|
| 1 | When did baby last sleep? | Sleep timeline row shows the clock start time (e.g. `01:30`) | timeline row "Slept 1 min", clock time column |
| 2 | How long did baby sleep today? | Duration in the same timeline row (e.g. "Slept 1 min") | same row |
| 3 | When did baby last eat? | "Last feed" stat card + timeline row clock time | `Last feed Breast · L16/R1 17 min ago` |
| 4 | Bottle or breast? | "Last feed" card shows `Breast · L16/R1` (latest feed = the breastfeed session); the earlier bottle is visible as its own `Bottle 90 ml` timeline row | stat card + timeline |
| 5 | How much bottle milk today? | `Bottle 90 ml` timeline row (only bottle logged) | timeline row |
| 6 | Next breast recommendation? | Breast banner: `Suggested next breast … Right` | `.breast-banner` text |
| 7 | When was the last diaper? | "Last diaper" stat card + its timeline row clock time (`01:48`) | `Last diaper Poop 0 min ago` |
| 8 | Pee, poop, both, or nothing? | "Last diaper" card: `Poop`; diaper summary: `2 total · 1 pee · 1 poop · 0 nothing` | `.diaper-summary-card` text |
| 9 | What happened today? | 5-row timeline: Diaper·Pee, Bottle 90ml, Slept, Breastfed, Diaper·Poop | `.timeline-row` list |
| 10 | Who logged each event? | Each row's avatar initial: `A` (Alice) on the first 4, `B` (Bob) on the diaper she logged | initials parsed from each timeline row |

Full captured dump for the final state (Alice, post-reload):

```json
{
  "lastFeed": "Last feed Breast · L16/R1 17 min ago",
  "lastDiaper": "Last diaper Poop 0 min ago",
  "diaperSummary": "Diapers today 2 total 1 pee 1 poop 0 nothing",
  "breastBanner": "Suggested next breast Right L R",
  "timelineRows": [
    "01:48  Diaper · Poop B",
    "01:31  Breastfed 17 min · L16/R1 A",
    "01:30  Slept 1 min A",
    "01:30  Bottle 90 ml A",
    "01:30  Diaper · Pee A"
  ]
}
```

Bob's brand-new-browser-session dump (fresh context, re-authenticated via a new magic link)
matched Alice's reloaded state exactly (same timeline row count, same last diaper, same last feed,
ignoring only the live-recomputed "X min ago" relative-time text, which legitimately advances
between the two dumps) — confirming the second user's device, after being fully logged out and
back in, reads identical data straight from Postgres.

## Guard behavior (AC3 — `requireOnboardedBaby()`)

Exercised as a natural side effect of the walkthrough, not a separate synthetic pass:
- Logged-out → `/login`: implicit at every fresh `/login` visit before verifying the magic link.
- Needs onboarding (no name yet) → `/onboarding`: both Alice and Bob hit this immediately after
  verifying their magic link.
- No household yet → `/onboarding/household`: Alice hits this after naming herself.
- Household with zero babies → `/onboarding/baby`: Alice hits this after creating her household.
- Happy path (onboarded, household, ≥1 baby) → correct baby with no redirect: all 4 guarded pages
  (Today, `/log/sleep`, `/log/feed`, `/log/feed/breastfeed`) resolved Elsa correctly for both
  users throughout the walkthrough — every quick action's guard-gated navigation succeeded with no
  redirect loop and no wrong-baby result.
- No back-button redirect loop observed between Today and any log page during the whole run.

## T3 gate — simulated network failure on Today's refresh path

Manual devtools-offline-style check for T3's gate ("a simulated network failure leaving prior
state on screen"), run against the same real dev stack (`docker compose up`, built SPA) as the
walkthrough above, plus the equivalent check for the post-guard `getToday()` fetch on the 3
`requireOnboardedBaby()`-guarded log pages (R11 review finding M1):

- Signed in as a real user (magic link) with a household and baby, then loaded `/log/sleep`,
  `/log/feed`, and `/log/feed/breastfeed` with the `GET /api/v1/babies/{id}/today` request
  forced to fail (Playwright route-abort standing in for devtools' offline toggle, against the
  live backend/Postgres — not a mocked client). Result: all 3 pages redirect to `/login`
  (`requireOnboardedBaby()`'s own fetches still succeed; the fault is injected only on the
  post-guard `getToday()` call) instead of hanging on "loading" forever — confirming the M1 fix.
  A fault-free control pass against the same 3 pages (no aborted request) rendered normally with
  no unwanted redirect, isolating the effect to the injected failure.
- Today (`/`) on a fresh load with both `GET /api/v1/babies/{id}/today` and
  `GET /api/v1/babies/{id}/events` forced to fail from the start: the page still reaches
  `status === 'ready'` (guard succeeded), stays on `/` (no redirect), shows the empty-state card
  (`.empty-card`) instead of hanging, and raises no unhandled page error — confirming
  `refreshTodayAndTimeline().catch(() => {})` degrades gracefully rather than leaving the page
  stuck on "loading".
- Today (`/`) with a *real* prior on-screen state: started an active sleep via the API, loaded
  Today normally (hero card shows "TestBaby is sleeping"), then forced the same two endpoints to
  fail and clicked the "Stop" quick action. `stopSleep()` itself succeeded against the live
  backend, but the follow-up `refreshTodayAndTimeline()` failed as injected; the hero card stayed
  on screen unchanged (`"TestBaby is sleeping"`) with `sleepActionError` showing `Failed to
  fetch`, rather than the screen blanking or resetting — the prior real state survived the failed
  refresh.

## Result

All mvp.md §20 bullets answered correctly from real Postgres data, across two accounts sharing one
household, surviving both a full page reload and a brand-new (re-authenticated) browser session.
Automation script: throwaway verification tool only (not committed — R12's Playwright suite is
the follow-up that should turn this script into real, checked-in tests), driven against
`docker compose up`'s dev stack.
