---
slug: today-refresh
title: Refresh Today on app resume + pull-to-refresh
created: 2026-07-26
updated: 2026-07-30
waypoint: spec-plan
status: approved
document: skipped
---

## Problem

Reopening the app shows stale data. Today's data is fetched exactly once, in the mount `$effect`
at `frontend/src/routes/+page.svelte:68-77` (`requireOnboardedBaby()` → `refreshTodayAndTimeline()`).
That effect reads no reactive state, so it never re-runs.

Nothing in `frontend/src` listens for the app becoming visible again — a repo-wide search finds
only `pointerdown`, `online`, `offline`, and the service-worker `load` handler. An installed PWA
resumes its existing document rather than reloading it, so the Today component never remounts and
the screen keeps showing whatever was fetched when it was last opened. If the other caregiver logs
a feed in the meantime, it does not appear until the user navigates away and back.

The only existing refetch triggers are: component mount, stop-sleep (`:146`), and delete-event
(`:266`). The 30s `setInterval` at `:108-110` only bumps `now` so relative-time labels tick — it
does not fetch.

Contributing: `getMe()` and `getCurrentHousehold()` hold module-level 60s TTL caches
(`lib/auth.ts:170-185`, `lib/households.ts:42-59`) that survive navigation, so a resumed session can
also route off a minute-old identity/baby list.

Not a cause, confirmed while investigating: `/api/*` is passed straight through by the service
worker (`static/sw.js:76-79`) and the backend sets no `Cache-Control`, so a fetch that does happen
returns fresh data.

## Scope

Today screen (`routes/+page.svelte`) only. Two triggers added:

1. **Resume-refresh** — refetch when the app becomes visible again, throttled to skip when the last
   fetch was recent.
2. **Pull-to-refresh** — drag down from the top of the Today screen past a threshold, release to
   refetch, with an in-app spinner that tracks the pull.

Out of scope: other routes, background polling, real-time push, offline write queue.

## Decisions

| Decision | Choice | Why |
|---|---|---|
| PTR mechanism | Custom touch gesture + in-app spinner | iOS standalone PWA has no native pull-to-refresh, and that's the primary install target. Native (Android-only) also does a full document reload, which flashes the shell and loses scroll. |
| Resume policy | Throttle: refetch only if last fetch > 30s ago | Avoids two GETs every time the user flicks between apps for two seconds; still feels instant on a real reopen. |
| Scope | Today route only | Matches the reported symptom; smallest blast radius. Shared-cache invalidation happens on the refresh path, not app-wide in the layout. |

## Behaviour spec

**Resume-refresh**
- On `visibilitychange` → `document.visibilityState === 'visible'`, and on `pageshow` (covers
  bfcache restores), run the refresh path if `Date.now() - lastFetchedAt > 30_000`.
- The refresh path invalidates `getMe()` and `getCurrentHousehold()` caches, then refetches
  `/today` + `/events`, then stamps `lastFetchedAt`.
- `now` is reset to a fresh `Date` on resume so relative-time labels ("2h ago") are correct
  immediately rather than up to 30s behind the interval tick.
- A failed refresh leaves existing state on screen — same policy as the current mount fetch, which
  deliberately swallows errors rather than blanking the screen.

**Pull-to-refresh**
- Gesture arms only when the document is scrolled to top (`window.scrollY <= 0`) at `touchstart`.
- Pull distance applies resistance (`delta / 2`), clamped to a max of 90px. Trigger threshold 70px.
- Below threshold: spinner fades/translates in proportionally, releasing snaps back with no fetch.
- At/past threshold: releasing pins the spinner at rest position and runs the same refresh path as
  resume (cache invalidation included — an explicit user pull should ignore the 30s throttle).
- While refreshing, further pulls are ignored.
- Offline (`isOnline()` false): the gesture still runs, the fetch fails, state is left as-is and
  the existing offline banner already communicates why.

**Gesture-conflict handling**
- Use `touchstart`/`touchmove`/`touchend` registered via `addEventListener` with `{ passive: false }`
  in an `$effect` (not Svelte event attributes) — `preventDefault()` on the pull is required to stop
  the browser's own overscroll, and that needs a non-passive listener.
- The timeline's long-press handlers are pointer-based and already cancel on >10px movement
  (`TAP_MOVE_TOLERANCE_PX`), and `handleTimelineRowPointerUp` no-ops once tracking is cancelled — so
  a pull that starts on a row cannot open Edit. Timeline rows sit below the fold anyway, where
  `scrollY > 0` leaves the gesture unarmed.
- Add `overscroll-behavior-y: contain` to `body` in `global.css` so Android Chrome's native
  pull-to-refresh doesn't fire on top of the custom one.

## Plan

### File map

| File | Change |
|---|---|
| `frontend/src/lib/components/PullToRefresh.svelte` | New. Owns the gesture, the pull-distance state, and the spinner indicator. Renders `children` beneath it. |
| `frontend/src/routes/+page.svelte` | New `refresh()` path (invalidate + refetch + stamp), resume-refresh `$effect`, wrap screen content in `PullToRefresh`. |
| `frontend/src/lib/i18n/locales/en.ts` | New `today.refresh.*` keys. |
| `frontend/src/lib/styles/global.css` | `overscroll-behavior-y: contain` on `body`. |

### Contracts

`PullToRefresh.svelte`:

```ts
interface Props {
	onrefresh: () => Promise<void>;
	children: Snippet;
}
```

- Component owns `pullDistance`/`refreshing` as local `$state` — page-local, nothing else reads it,
  so no `.svelte.ts` shared module (ref 03: reach for shared state only when genuinely
  cross-component).
- Awaits `onrefresh()`, always clearing `refreshing` in a `finally` so a rejected refresh can't wedge
  the indicator. Swallowing vs. surfacing the error stays with the caller.
- Indicator uses the existing `Spinner.svelte` (`size`/`color` props) rather than a new spinner.
- Scoped `<style>` using `--color-*` tokens; no new hex values (ref 04).

`+page.svelte`:

```ts
async function refresh(): Promise<void>   // invalidate me+household caches → refreshTodayAndTimeline() → lastFetchedAt = Date.now()
let lastFetchedAt = 0                     // plain let, not $state — read by the throttle, never rendered
```

- The mount effect calls `refresh()` so `lastFetchedAt` is stamped from the first load.
- Existing `refreshTodayAndTimeline()` callers (stop-sleep, delete-event) switch to `refresh()` so
  every fetch path stamps the timestamp.

### i18n keys

```ts
today: {
	refresh: {
		pull: 'Pull to refresh',
		release: 'Release to refresh',
		refreshing: 'Refreshing…'
	}
}
```

Rendered in a visually-hidden `role="status"` live region driven by pull state — the spinner itself
is `aria-hidden`. No user-facing literal strings in the component (ref 06, hard rule).

### Tasks

1. `global.css` — `overscroll-behavior-y: contain` on `body`.
2. `en.ts` — add `today.refresh.*`.
3. `PullToRefresh.svelte` — gesture, indicator, a11y live region.
4. `+page.svelte` — `refresh()`, `lastFetchedAt`, resume `$effect` (`visibilitychange` + `pageshow`,
   cleanup returned), swap the two existing `refreshTodayAndTimeline()` call sites, wrap content.

### Verification

The frontend has no test runner (no vitest/playwright in `package.json`), so the gates are the CI
checks, all four run from `frontend/`:

```
npm run lint && npm run check && npm run format:check && npm run build
```

Plus manual: background/foreground the app after logging an event from another device (or another
browser profile) and confirm Today updates; pull down on Today and confirm the spinner tracks,
releases, and refetches; confirm a pull that starts on a timeline row does not open Edit.

## Risks

- **Touch-only gesture.** Desktop/mouse users get no pull-to-refresh. Acceptable — the app is a
  mobile PWA — but resume-refresh covers desktop tab-switching, which is the desktop equivalent.
- **`pageshow` + `visibilitychange` can both fire** on a bfcache restore. The 30s throttle
  naturally collapses the duplicate; no extra guard needed.
- **`100dvh` + `preventDefault`.** Over-eager `preventDefault` on `touchmove` can break normal
  scrolling. Only call it while the gesture is armed and the pull is downward.
