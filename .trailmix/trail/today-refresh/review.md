---
slug: today-refresh
title: Refresh Today on app resume + pull-to-refresh
created: 2026-07-26
updated: 2026-07-26
waypoint: review
status: approved
verdict: pass-with-notes
---

## Gates

All four CI checks green from `frontend/`: `lint`, `check` (236 files, 0 errors), `format:check`,
`build`. No test runner exists in this repo's frontend, so there is no automated coverage of the
gesture or the resume trigger — the behaviour is verified manually only. That gap is pre-existing,
not introduced here.

## Findings — second pass (bug/breaking-change focus)

### HIGH — fixed

**`pageshow` fires on cold load, not just bfcache restores.** The handler was registered
unguarded, so on every fresh load it ran after the mount fetch was already in flight but before it
resolved (`lastFetchedAt` still `0`, so the 30s throttle let it through). Two consequences: it
called `invalidateMeCache()` + `invalidateHouseholdCache()`, wiping the caches the route guard had
just populated — reintroducing the redundant `/auth/me` + `/households/current` pair on the next
navigation, the exact regression the first pass caught elsewhere — and, once `baby` was set, it
fired a duplicate Today/events fetch on top of the mount one.

Fixed by gating the `pageshow` handler on `event.persisted`, which is true only for the bfcache
restore the listener exists to catch. `visibilitychange` doesn't fire on initial load, so it needed
no equivalent guard. A first fetch that fails still leaves `lastFetchedAt` at `0`, so a later
resume correctly refreshes.

### MED — fixed

**Pinch-zoom was blocked at the top of the page.** `handleTouchStart` required a single touch, but
`handleTouchMove` did not — so a second finger landing mid-pull kept the gesture armed and kept
calling `preventDefault()`, suppressing the pinch. The move handler now disarms when the touch
count changes.

### LOW — known, unfixed

**Concurrent refreshes can land out of order.** Nothing serializes `refreshTodayAndTimeline()`.
Two triggers can overlap — e.g. backgrounding and foregrounding while the mount fetch is still in
flight (`lastFetchedAt` is still `0`, so the throttle lets the resume through), or pulling while a
resume refresh runs (the component's `refreshing` guard blocks a second *pull*, but a resume
refresh doesn't set it). If the older response resolves last it overwrites `today`/`eventsById`
with staler data. Self-corrects on the next refresh, and the window is a few hundred ms.

Not fixed because the honest fix is a request-generation counter or an AbortController threaded
through `getToday`/`getEvents`, which is more machinery than the symptom justifies. Worth doing if
a "data flickered backwards" report ever appears.

**A hung fetch pins the spinner indefinitely.** `onrefresh` has no timeout, so if a request never
settles, `refreshing` stays true and the indicator spins forever. Pre-existing class of issue —
no fetch in this codebase has a timeout — so fixing it here would be a local patch on a global
gap.

### Breaking-change sweep — clear

- `en.ts` is the only file under `locales/`, so added keys can't desynchronize a sibling dictionary
  against `Dictionary = typeof en`.
- No component in `src/` declares `overflow-y`/`overflow: auto|scroll`, so the new
  `overscroll-behavior-y: contain` on `body` has no nested scroll container whose chaining it could
  change. Its only effect is at the document level, which is the intent.
- Stop-sleep and delete-event refetches are byte-identical to `main` after the first-pass fix.
- The component's listeners are registered and torn down inside its own `$effect`, and it mounts
  only on the Today route, so no other screen's touch handling is touched.

## Findings — first pass

### HIGH — fixed during review

**Cache invalidation on mutation refetches would have undone the page-load-perf trail.** The
approved plan said stop-sleep and delete-event should move onto `refresh()` so every fetch path
stamps `lastFetchedAt`. But `refresh()` also drops the `getMe`/`getCurrentHousehold` caches, so
those two mutations would have forced a fresh `/auth/me` + `/households/current` pair on the next
navigation — exactly the two round trips `page-load-perf` was written to remove.

Fixed by moving the `lastFetchedAt` stamp into `refreshTodayAndTimeline()` instead: every fetch
path still feeds the throttle, but only resume and pull invalidate the identity caches. Stop-sleep
and delete-event stay on `refreshTodayAndTimeline()`, unchanged from before this trail.

### MED — fixed during review

**Live region was conditionally rendered.** The `role="status"` span only entered the DOM at the
moment its text appeared, which screen readers frequently miss. Now always present, with empty text
when idle, so only the text content changes.

### LOW — accepted, not fixed

**Mid-gesture reversal may need a second touch.** Pull down 30px, change your mind and drag back
up without lifting: the handler correctly disarms and hands the gesture back, but because earlier
`touchmove`s in the same sequence called `preventDefault()`, some browsers (notably iOS Safari)
won't resume scrolling until the finger lifts and re-touches. Standard for hand-rolled PTR; fixing
it means tracking an intent threshold before the first `preventDefault`, which costs more
complexity than the annoyance is worth.

**`onrefresh` rejection is the caller's problem.** If a caller passes a promise that rejects, the
async touch handler produces an unhandled rejection. The `finally` still clears `refreshing`, so
the indicator can't wedge. Deliberate per the plan's contract — the Today page passes
`refreshQuietly()`, which never rejects.

## Manual verification still owed

Not yet done — needs a real device. Ordered by risk:

1. **iOS rubber-band vs. the indicator.** On iOS, dragging down at `scrollY: 0` starts the
   overscroll bounce, and once the browser has committed to that scroll the `touchmove` can arrive
   with `cancelable: false`, making our `preventDefault()` a silent no-op. If that happens the
   bounce and the indicator both move and the pull looks doubled. Static analysis cannot settle
   this. Remedy if it shows up: `overscroll-behavior-y: none` instead of `contain` — not applied
   pre-emptively, since `none` also removes the bounce app-wide, a visible change to how every
   screen feels.
2. Background/foreground the app after logging an event from another device; confirm Today updates.
3. Pull down on Today; confirm the spinner tracks the finger, snaps back below threshold, and
   refetches past it.
4. Confirm a pull that starts on a timeline row does not open Edit. `.timeline-row` sets
   `touch-action: manipulation`, which still permits panning, so `touchmove` stays cancelable there
   — the pull should work from a row, and the row's own >10px cancel should suppress the tap.
5. Confirm normal scrolling is unaffected once the page is scrolled down.
