---
slug: today-fixes-and-component-tests
title: Today-view fixes, chart padding, zoom lock, and the component-test layer
waypoint: handoff
status: uncommitted
created: 2026-07-31
updated: 2026-07-31
branch: fix/today-yesterday-timeline
base: 5a80e42 (origin/main)
---

Session handoff written before a devcontainer rebuild. Everything below is **uncommitted work in
the tree** — the repo is bind-mounted from the host, so it survives a rebuild, but nothing is
protected by a commit yet.

## Why the rebuild is needed

The `component` Vitest project renders Svelte components in a real Chromium. The browser's shared
libraries are system packages that must be installed as root, and `postCreate.sh` deliberately
drops the vscode NOPASSWD sudoers rule as its final step so agents cannot escalate. Nothing can
`apt-get` after the container starts, so the libraries were added to `.devcontainer/Dockerfile` —
which only takes effect on a rebuild.

Until then: `npm run test:unit` passes in this container, `npm test` fails at browser launch.

## What survives the rebuild, what does not

| | Fate |
| --- | --- |
| Repo working tree (all changes below) | **Survives** — bind-mounted from the host |
| `frontend/node_modules` | **Survives** — inside the bind mount |
| `~/.cache/ms-playwright` (~1 GB Chromium) | **Lost** — container layer; `postCreate.sh` re-downloads it |

## After the rebuild — the one command that proves it worked

```
cd frontend && npm test
```

Expect **161 passed** — 142 `unit` + 19 `component`. If it fails at browser launch instead of on
an assertion, the Dockerfile layer did not take; confirm the rebuild was a full
*Rebuild Without Cache* rather than a restart.

## Changes in the tree

Four user-requested fixes, then the test layer.

### 1. Zoom disabled
`frontend/src/app.html` — viewport gains `maximum-scale=1, user-scalable=no`. Flagged at the time
that this opts out of WCAG 2.1 SC 1.4.4 (Resize Text); confirmed as intended.

### 2. Weight-chart x-axis padding
`frontend/src/lib/weight-chart.ts` — `mapX` maps onto `[inset, width − inset]` via a new
`X_INSET_FRACTION = 0.06`, so the first and last readings no longer sit on the plot edges.
Secondary benefit: x-axis labels are centred on their point and the component's `MARGIN_RIGHT` is
only 10px, so the final label used to overhang the card. Gridlines still span the full width.
Tests updated in `weight-chart.test.ts` (the `[0, WIDTH/2, WIDTH]` assertion became
`[18, WIDTH/2, WIDTH−18]`), plus a new symmetry test.

### 3. Today view now shows Yesterday as a second section
Chosen over a rolling 24h window (user's counter-proposal) — predictable calendar boundaries, and
it reuses the backend's existing per-date `/events?date=` endpoint, so **no backend change was
needed**.

- `frontend/src/lib/today-view-model.ts` — `TodayViewModel` gains `yesterdayEvents`;
  `buildTodayViewModel` takes a third, defaulted `yesterdayEvents` param and both days map through
  a shared `toTimelineEvent`.
- `frontend/src/routes/+page.svelte` — `refreshTodayAndTimeline` fetches every needed date in one
  `Promise.all`. Timeline renders per-section from a `timelineSections` derived, empty days
  dropped.
- Days are split by **local** calendar date, not UTC — see §3a.
- Two deliberate knock-on changes: `hasTodayEvents` (today only) still gates the "nothing logged
  yet today" card, while the broadened `hasEvents` (either day) gates the stat row — which reports
  *last* sleep/feed/diaper and so should not vanish after a quiet morning.

### 3a. Local-day bucketing (timezone fix)

The first cut of §3 fetched `/events?date=` for the UTC dates of today and yesterday, matching the
backend's day convention (`EfEventService.GetEventsForDateAsync` buckets by UTC day; a baby has no
timezone field, an accepted MVP simplification). But the timeline renders every row through
`formatClockTime`, which is **local**, and labels the sections with the local words "Today" and
"Yesterday". Those agree only at offset 0. In Stockholm (UTC+2) the UTC day `2026-08-01` runs from
local 02:00 that day to local 02:00 the next, which produced three bugs:

1. A 01:00 night feed (23:00Z the previous day) appeared under **Yesterday** — the wrong section
   for a night-feed tracker's core case.
2. The Yesterday section's clock column read `01:00, 23:30, 22:00` — correct in UTC, nonsense
   read locally.
3. Between local midnight and 02:00, *both* headings were a full day out.

Fixed client-side, where the viewer's zone actually is — no backend change, no household-timezone
field. `today-view-model.ts` gains two exported pure functions:

- `utcDatesForLocalDays(now, dayCount)` — the UTC dates that must be fetched to fully cover the N
  most recent *local* days. Derived from each day's real endpoints, because which UTC days a local
  day touches depends on the sign of the offset (Stockholm `[D, D-1, D-2]`, New York
  `[D+1, D, D-1]`). Returns 2 dates at UTC, 3 anywhere else — so this costs **one extra
  `/events` round trip**, on an index seek.
- `splitByLocalDay(events, now)` — buckets the pooled responses by local calendar date and sorts
  each bucket newest-first. The sort is not optional: the pool concatenates per-UTC-day responses
  that are each internally ordered but not with respect to each other, which is what caused (2).
  Rows outside both days are dropped; `utcDatesForLocalDays` over-fetches by design.

Knock-on: `diaperCounts` no longer comes from `/today`. That field is a UTC-day tally
(`TodaysDiapersQuery`) and would have contradicted the local-day timeline directly above it —
"2 today" over three visible diaper rows. `buildTodayViewModel` now tallies it from local-today's
events, mirroring the backend's rule (`both` counts toward pee *and* poop; only a genuinely empty
diaper is `nothing`). `lastSleep`/`lastFeed`/`lastDiaper` are unaffected — `LatestOfTypeQuery` has
no date filter, so they were never day-scoped.

15 new unit tests cover both functions plus the diaper tally, including the small-hours window, a
month/year rollover, and a 25-hour fall-back DST day. The fetch-then-split *pipeline* was also
verified end-to-end against a fake UTC-bucketing backend (throwaway, not committed): every row
lands on the local day its clock time reads.

Still UTC-bucketed and deliberately untouched: the default `measuredOn` on the weight screens.

### 4. "See all" removed
It was dead text from the design handoff, never wired to anything, with no history route to point
at. Removed the `<span>`, the `.timeline-see-all` CSS, and the `seeAll` i18n key (replaced by
`yesterdayHeading`).

### 5. Component-test layer (new)

`frontend/vite.config.ts` now defines two Vitest projects:

| Project | Covers | Environment |
| --- | --- | --- |
| `unit` | `src/**/*.test.ts` minus `components/` | node |
| `component` | `src/lib/components/**/*.test.ts` | real Chromium via Playwright |

Split by **directory**, not by a `*.svelte.test.ts` suffix — that suffix is already claimed by the
rune-module naming convention, and a suffix glob would drag the node-only
`i18n/state.svelte.test.ts` into the browser.

New test files:
- `Timeline.test.ts` (19) — see §5a.
- `Button.test.ts` — the `pending` state, and the `fullWidth` default derived from `variant`.
- `TextField.test.ts` — label/input association, and write-back through `bind:value`. That last
  one targets the `ad82536` bug class, where a dead template effect still *looked* alive because
  the browser manages an input's own value.
- `SavedConfirmation.test.ts` — the `backLabel ?? t().common.backToToday` fallback and the
  optional `secondaryAction` branch.

Supporting changes:
- `frontend/src/vitest-browser.d.ts` (new) — `/// <reference types="@vitest/browser/matchers" />`,
  without which `expect.element` and the jest-dom matchers fail `svelte-check`.
- `frontend/package.json` — `test:unit` / `test:component` scripts, and four new devDependencies.
- `.github/workflows/ci.yml` — a `npx playwright install --with-deps chromium` step.
- `.github/instructions/references/frontend/05-code-quality.md` — rewritten. It previously asserted
  "There is no component-test or E2E layer", which would have led a future agent to delete this
  work as out of scope.

### 5a. Timeline extraction — replacing the hand-check

The Today screen's three data states (normal day / today-empty-yesterday-full / brand-new baby)
were originally listed as a manual check. They are covered by tests now, in two layers.

**Pure layer** — `toTodayScreenLayout(model)` in `today-view-model.ts` returns
`{ sections, showEmptyCard, showStats }`, lifting three `$derived` booleans out of the route. The
combinations are asymmetric on purpose and were the easiest thing on the screen to get subtly
wrong: `showEmptyCard` is today-only, `showStats` counts either day (the stat row reports the
*last* sleep/feed/diaper, which are unbounded, so a quiet morning after a busy night must not blank
it), a running breastfeed raises the stats and suppresses the card with no logged event anywhere,
and `awakeSince` suppresses the card without raising the stats. 6 unit tests.

**Component layer** — `src/lib/components/Timeline.svelte`, carved out of the route: ~75 lines of
markup, the whole gesture recogniser, and ~110 lines of CSS moved verbatim. It takes `sections` as
a prop and reports outward through `onEventTap` / `onEventLongPress` / `onCancelDelete` /
`onConfirmDelete`; navigation, the delete request and `deleteConfirmEventId` stay in the route, so
the state machine was not split in half. 19 component tests in real Chromium: heading rendering and
order, row order, the three time-column shapes, tap vs. long press vs. drag-past-tolerance vs.
finger jitter, and the full delete-confirm flow including tap-outside-to-dismiss and the
tap-on-the-buttons case that a reversed containment check would break.

Two incidental fixes fell out of this:

- The tap-outside handler used `document.querySelector('[data-event-id="…"]')`. It now walks up
  from the event target with `closest()` — no document-wide query, and no dependence on the
  component being the only timeline on the page.
- **`test.env.TZ` does not reach the browser.** The `component` project declared
  `env: { TZ: 'Europe/Stockholm' }`, but that sets the variable on the *Node* process; Chromium is
  a separate process and was rendering at UTC. Caught by the first component test to assert a clock
  time (`10:00–10:30` instead of `12:00–12:30`). Fixed with
  `playwright({ contextOptions: { timezoneId: 'Europe/Stockholm' } })` in `vite.config.ts`. Both
  pins now exist and must be kept in sync — documented in `05-code-quality.md`. Any earlier
  component test touching dates would have silently run at the wrong zone.

`.gitignore` gained `.vitest-attachments` and `__screenshots__` — Vitest browser mode writes both
on failure, and neither is a checked-in baseline.

### 6. Devcontainer

- `Dockerfile` — new layer with 20 Chromium runtime libraries. Note these are Ubuntu **noble**
  package names: the `t64` suffixes (`libasound2t64`, `libcups2t64`, `libatk1.0-0t64`, …) are
  noble's 64-bit-`time_t` renames and are *not* interchangeable with the jammy names most examples
  online still show. To refresh after a Playwright major upgrade:
  `npx playwright install-deps --dry-run chromium`.
- `postCreate.sh` — downloads Chromium (per-user, needs no root, must stay above the sudo-hardening
  step) and adds a Chromium line to the verification banner. **Also fixes a pre-existing bug**: the
  "Install npm dependencies" block tested `/workspace/package.json`, which never matched —
  `devcontainer.json:47` sets `workspaceFolder` to `${localWorkspaceFolder}`, so no `/workspace`
  exists, and the repo root has no `package.json` anyway (the npm project is `frontend/`). That
  block had been silently printing "No package.json yet, skipping" on every create. It now points
  at `frontend/`, wrapped in a subshell so its `cd` cannot leak into later steps.

Cost of the above: container creation now downloads ~1 GB of browser, and `npm install` for the
frontend actually runs for the first time.

## Verification status

| Gate | Result |
| --- | --- |
| `npm run lint` | pass |
| `npm run format:check` | pass |
| `npm run check` | pass — 340 files, 0 errors |
| `npm run test:unit` | pass — 163 |
| `npm test` (both projects) | pass — 201 |
| `npm run build` | pass |

All of the above re-run in the rebuilt devcontainer on 2026-07-31, which settles the one open
question: the Dockerfile's 20 apt packages were previously only `--dry-run` resolved, never built.
Chromium now launches from `~/.cache/ms-playwright` and the `component` project passes 19/19 in
this container — no `mcr.microsoft.com/playwright` image needed.

The manual timeline check this section used to call for is gone — see §5a. The chain is covered
end to end now: bucketing (§3a), which blocks appear (§5a pure layer), and the rendered markup and
gestures (§5a component layer).

Still unverified by anything automated: the Today screen *assembled* — the route wiring `layout`
and `Timeline` together against a live backend. That is the E2E layer the repo has decided not to
build, not a gap in this work.

## Next steps

1. ~~Rebuild the devcontainer (without cache).~~ Done.
2. ~~`cd frontend && npm test` → expect 161 passed.~~ Done — 161 passed.
3. ~~Hand-check the three timeline states above.~~ Replaced by tests — §5a.
4. Commit. Nothing on this branch is committed yet; it sits directly on `origin/main` (`5a80e42`)
   with no unmerged commits of its own, so it is not stacked and needs no rebase.
