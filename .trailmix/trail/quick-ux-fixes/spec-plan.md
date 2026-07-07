---
slug: quick-ux-fixes
title: Loading spinner + faster auto-redirects
created: 2026-07-07
updated: 2026-07-07
waypoint: spec-plan
status: approved
document: skipped
---

## Problem

Three small UX gaps found while using the app:

1. Tap-to-log actions (diaper, bottle, breastfeed, sleep start/stop, save/submit buttons across
   onboarding/login/edit flows) take ~100-300ms round-trip with no visual feedback — just a
   disabled state. Feels laggy.
2. After completing a feeding (bottle or breastfeed), the saved-confirmation screen requires a
   manual tap on "Back to today" — no auto-return.
3. `log/diaper/+page.svelte` auto-returns to Today after a diaper save, but the delay
   (`setTimeout(handleBackToToday, 2000)`, `src/routes/log/diaper/+page.svelte:76`) is 2s — too
   slow.

Scope for (1), per human confirmation: cover all tap-to-log buttons app-wide, not just the
shared `Button` component.

## Fix

### 1. Spinner
- New `frontend/src/lib/components/Spinner.svelte`: small CSS-animated ring, `size` (default 16)
  and `color` (default `currentColor`) props — matches existing icon-component conventions
  (`icons/SleepIcon.svelte` etc).
- `Button.svelte`: add `pending?: boolean` prop. When true, force-disable and render `<Spinner
  color="currentColor" />` in place of `children`. `currentColor` inherits per-variant text
  color, so it works for `primary`/`text`/`text-muted` without extra props.
- `QuickActionButton.svelte`: add `pending?: boolean` prop. When true, force-disable and render
  `<Spinner />` in place of the `icon` snippet (label stays).
- Wire `pending` through to every existing per-action pending/status flag:
  - `routes/+page.svelte` — sleep-toggle `QuickActionButton` ← `sleepActionPending`.
  - `routes/log/diaper/+page.svelte` — per-tile spinner (tiles trigger the save directly, no
    separate Save button): track `savingType` and swap that tile's icon for a spinner when
    `savingType === type`.
  - `routes/log/feed/bottle/+page.svelte` — `Save` `Button` ← `status === 'saving'`.
  - `routes/log/feed/breastfeed/+page.svelte` — `start-btn`×2 ← `startPending` (per-button, only
    the clicked side spins — track `startingSide`), `switch-btn` ← `switchPending`, `Finish`
    `Button` ← `finishPending`.
  - `routes/log/sleep/+page.svelte` — `Stop` `Button` ← `stopPending`.
  - `routes/log/{diaper,feed,sleep}/[eventId]/+page.svelte` — `Save` `Button` ←
    `status === 'saving'`.
  - `routes/onboarding/+page.svelte`, `routes/onboarding/baby/+page.svelte`,
    `routes/onboarding/join/+page.svelte` — submit `Button` ← `status === 'saving'/'joining'`.
    Drop the existing `status === 'saving' ? loading-text : label` ternaries in favor of the
    spinner (keep the label static).
  - `routes/login/+page.svelte` — submit + resend `Button`s ← `busy`. Same ternary→spinner swap.

  Out of scope: the diaper/bottle *preset selection* tiles themselves are synchronous (just set
  local state); no spinner needed there. Edit-event tiles (`[eventId]` diaper) are also
  selection-only — only their `Save` button hits the network.

### 2. Feeding auto-return
- `routes/log/feed/bottle/+page.svelte` and `routes/log/feed/breastfeed/+page.svelte`: add the
  same `$effect` pattern already used in diaper (`+page.svelte:74-78`) — on entering the saved
  state, `setTimeout(handleBackToToday, 1000)`, cleared on unmount.

### 3. Diaper redirect timeout
- `routes/log/diaper/+page.svelte:76` — change `2000` to `1000`.

## Verification
- `npm run check` / existing frontend test suite (if present) stays green.
- Manual: log a diaper, bottle, breastfeed, and sleep start/stop; confirm a spinner shows during
  the network round-trip and auto-return fires at ~1s for diaper and both feed types.
