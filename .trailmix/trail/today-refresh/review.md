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

## Findings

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

Not yet done — needs a real device:

1. Background/foreground the app after logging an event from another device; confirm Today updates.
2. Pull down on Today; confirm the spinner tracks the finger, snaps back below threshold, and
   refetches past it.
3. Confirm a pull that starts on a timeline row does not open Edit.
4. Confirm normal scrolling is unaffected once the page is scrolled down.
