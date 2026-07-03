# Quick-action flows — done

Built the Diaper/Bottle/Sleep/Breastfeed logging flows (design handoff Round 2) and wired them to
Today's quick-action buttons. Tracked as tasks #7–#15 in this session.

## Status

| # | Task | Status |
| - | --- | --- |
| 7 | Extend mock state: sleep/breastfeed sessions, log/undo functions | done |
| 8 | Extend format.ts + i18n dictionary for log flows | done |
| 9 | Extract shared components: OfflineBanner, LogScreenHeader, SavedConfirmation, BreastIcon | done |
| 10 | Add `$lib/online.svelte.ts`, wire via root layout | done |
| 11 | Wire Today's quick-action buttons + swap breastfeed timeline icon to BreastIcon | done |
| 12 | Build `/log/diaper` and `/log/feed/bottle` routes | done |
| 13 | Build `/log/feed` (type picker) and `/log/feed/breastfeed` routes | done |
| 14 | Build `/log/sleep` route | done |
| 15 | Lint, format, type-check, drive all 4 flows end-to-end in browser | done |

All four flows were driven end-to-end in a real browser (Playwright + Chromium, against the
built SPA served by the .NET backend on a local Postgres) covering sign-up → onboarding →
Today → diaper/bottle/breastfeed/sleep → saved → back to Today, with the resulting timeline
entries and "last X" cards verified on screen. `npm run lint`, `npm run format:check`, and
`npm run check` all pass with zero errors/warnings.

## Resolved issue

`npm run lint`'s 10 `svelte/prefer-svelte-reactivity` errors in
`frontend/src/lib/mock/state.svelte.ts` (plain `new Date()` inside exported functions, where the
rule requires `SvelteDate`) were fixed by importing `SvelteDate` from `svelte/reactivity` and
using it in place of `new Date()` in `logDiaper`, `logBottle`, `startSleep`, `stopSleep`,
`startBreastfeed`, `switchBreastfeedSide`, and `finishBreastfeed`. The rule only flags `new Date()`
written inside a top-level `export`ed function body (verified from the rule's source), which is
why `seedDemoToday`'s and the non-exported `segmentMinutes`'s plain `Date` usage were never
flagged and didn't need changing.

## What's already built (tasks 7–8)

- `mock/state.svelte.ts`: `TodaySnapshot.sleepingSince`/`.activeBreastfeed`, `Household.currentUserId`,
  and `startSleep`/`stopSleep`/`logDiaper`/`logBottle`/`startBreastfeed`/`switchBreastfeedSide`/
  `finishBreastfeed`/`undoLastEvent`/`getCurrentUserInitial`.
- `format.ts`: `formatTimer` (mm:ss for the live breastfeed timer), `sortedBreastSides` (descending
  L/R order — matches both the Today mockup's "L10/R8" and the Saved screen's "R9/L8").
- `en.ts`: full `log.*` dictionary section (diaper/feed/bottle/breastfeed/sleep) plus `common.save`/
  `undo`/`backToToday`/`justNow`/`back`/`offlineBanner` (offlineBanner moved here from `today.*`
  since it's now shared chrome, not Today-specific).
- `BreastIcon.svelte`: overlapping-circles glyph (sage, two circles at 60% opacity offset), scaled
  to the existing icon components' 18×18 viewBox convention.

## Design reference for the remaining work

Pulled directly from `frontend/design_handoff_babytabs/Baby Tracker.dc.html` (Round 2, lines
578–852) so the rest of this doesn't need to re-open that file.

### Shared layout pattern (Diaper / Bottle / Feed-type-picker only)

Back chevron + `"{babyName} · now"` (dictionary: `log.nowContext`) + spacer, on one row; screen
title below (24px/800). Padding `70px 22px 40px`, gap 16px — same shell as onboarding screens.
Back chevron navigates: diaper → `/`, feed-picker → `/`, bottle → `/log/feed` (one level up).
**Sleep-active and breastfeed side-picker/active-session screens have NO header/back chevron** —
they're focused timer screens, not casually dismissable.

### Diaper (`/log/diaper`)

- Title: `log.diaper.title` ("Log diaper"). 2×2 grid, tap-to-log (no separate Save button):
  - Pee: filled circle `var(--color-diaper-pee)`
  - Poop: filled circle `var(--color-diaper-poop)`
  - Both: two overlapping circles (cx 10/16 of 26, r 8, pee-blue then poop-brown opacity 0.9) —
    one-off inline SVG, not worth componentizing
  - Nothing: circle, no fill, stroke `var(--color-text-disabled)` width 2
- `log.diaper.addNote` ("Add note", sage text link) reveals a note field (`log.diaper.noteLabel`) —
  no mockup for the expanded state, keep minimal.
- Saved: icon circle tint `rgba(143,184,168,0.18)`, checkmark stroke `var(--color-sage)`.
  Title `log.diaper.savedTitle` ("Diaper logged"), subtitle `log.diaper.saved(typeLabel)`
  ("Pee · just now"). Actions: **Undo** (fully wired — calls `undoLastEvent()`) · Back to Today.

### Bottle (`/log/feed/bottle`)

- Title: `log.bottle.title` ("Log bottle"). 2×2 grid: 30/60/120 ml unselected (surface bg), selected
  amount filled peach (`var(--color-peach)` bg, `var(--color-peach-text-on)` text, weight 800).
  `log.bottle.customAmount` row reveals a numeric field (`log.bottle.customAmountLabel`) — no
  mockup for expanded state either.
- Explicit `common.save` primary button (disabled until an amount is chosen).
- Saved: icon tint `rgba(227,160,114,0.18)`, stroke `var(--color-peach)`. Title
  `log.bottle.savedTitle` ("Bottle logged"), subtitle `log.bottle.saved(amountMl)` ("90 ml · just
  now"). Actions: **Undo** (wired) · Back to Today.

### Feed type picker (`/log/feed`)

- Title `log.feed.title` ("Log feed"). Two option rows:
  - Breast: bordered (`1.5px solid var(--color-sage)`) on surface bg, `BreastIcon` (sage),
    `log.feed.breastTitle`/`breastSubtitle` ("Breast" / "Track left/right, switch sides") →
    `goto('/log/feed/breastfeed')`
  - Bottle: no border, existing `BottleIcon`, `log.feed.bottleTitle`/`bottleSubtitle` ("Bottle" /
    "Log an amount in ml") → `goto('/log/feed/bottle')`
- If `mock.today.activeBreastfeed` is already set when Today's Feed button is tapped, skip this
  picker entirely and go straight to `/log/feed/breastfeed` (task #11).

### Breastfeed (`/log/feed/breastfeed`) — no header, step derived from mock state

Local state: `saved` boolean + captured summary. Step = `saved ? 'saved' : activeBreastfeed ? 'active' : 'side'`.

- **side** (no active session): title `log.breastfeed.sideTitle` ("Start breastfeeding"). Banner
  (sage tint bg/border, radius 18): `log.breastfeed.suggestedStartBefore` + bold
  `t().today.breast.left/right` value, based on `mock.today.suggestedBreastSide`. Two buttons:
  suggested side filled sage (`log.breastfeed.startLeft`/`startRight`), other outlined/surface.
  Tapping either calls `startBreastfeed(side)`. **Disable both when offline** (starting a timer).
- **active**: title `log.breastfeed.activeTitle` ("Breastfeeding"), subtitle
  `log.breastfeed.total(duration)` ("Total 14 min", from `formatDuration`). Current-side card:
  label `log.breastfeed.currentSideLabel` ("Current side"), value `"{Left/Right} · {mm:ss}"` using
  `formatTimer` on a 1s-ticking `now` (same `$effect`+`setInterval` pattern as Today's `+page.svelte`).
  Breakdown card (`log.breastfeed.sessionTitle`, "This session"): one row per side, **inactive side
  listed first**, each showing `formatDuration(minutes)` — order is descending by total minutes
  (same rule as `sortedBreastSides`, reuse it). Bottom row: `log.breastfeed.switchTo(otherSideLabel)`
  (secondary, surface-alt bg, calls `switchBreastfeedSide()`) + `log.breastfeed.finish` (primary
  sage, calls `finishBreastfeed()`, captures the result, sets `saved = true`). **Disable Finish when
  offline** (stopping a timer); Switch is not timer start/stop, leave it enabled offline.
- **saved**: icon tint `rgba(143,184,168,0.18)`, stroke sage. Title `log.breastfeed.savedTitle`
  ("Feed logged"), subtitle reuses `t().today.timeline.breastfeed(duration, ...sortedBreastSides(...))`
  ("Breastfed 17 min · R9/L8"). **Actions: Back to Today only** — the mockup shows "Edit" here, but
  there's no edit-event screen yet (that's Round 4, out of scope for this task) so it would be a
  dead link. Flagged as an intentional scope trim, not a silent deviation.

### Sleep (`/log/sleep`)

No type-picker step — Today's "Start sleep" button calls `startSleep()` directly then navigates
here (task #11). This route just renders based on `mock.today.sleepingSince`.

- **active**: concentric-circle icon (96px outer `rgba(143,184,168,0.14)`, 64px inner
  `rgba(143,184,168,0.22)`, centered `MoonIcon` sage). Title `log.sleep.activeTitle(babyName)`
  ("Elsa is sleeping"), subtitle `log.sleep.startedAgo(duration)` ("Started 32 min ago") — live via
  1s-ticking `now`, same pattern as Today. Full-width primary "Stop sleep" (`log.sleep.stop`) pinned
  to bottom, calls `stopSleep()`, captures `{durationMinutes, startedAt, endedAt}`, sets saved=true.
  **Disable when offline** (stopping a timer).
- **saved**: icon tint sage. Title `log.sleep.savedTitle` ("Nap logged"), subtitle
  `log.sleep.saved(duration, startClock, endClock)` ("32 min · 14:05–14:37", both clock times via
  `formatClockTime`). **Actions: Back to Today only** (same Edit-not-built rationale as breastfeed).
- If the route is opened with no active session and nothing just saved (e.g. refresh after
  stopping), redirect to `/`.

## Planned shared components (task 9, not yet built)

- **`OfflineBanner.svelte`**: extract from Today's `+page.svelte` inline markup (the dismissable
  red-tinted banner), reading `t().common.offlineBanner`. Used by Today + sleep-active +
  breastfeed-active/side (3+ call sites justifies the extraction).
- **`LogScreenHeader.svelte`**: back-chevron row + title, for diaper/bottle/feed-picker (3 call
  sites). Props: `babyName`, `title`, `onback`.
- **`SavedConfirmation.svelte`**: icon-circle + title/subtitle + optional secondary action (Undo) +
  Back to Today, for all 4 saved screens. Props: `accentColor`, `tintBackground`, `title`,
  `subtitle`, `secondaryAction?: {label, onclick}`, `onBackToToday`.

## Task 10 — `$lib/online.svelte.ts`

Move the `online`/`offline` window-listener `$effect` out of Today's `+page.svelte` into a shared
runes module (`isOnline()` reader + `initOnlineTracking()` wired once from root `+layout.svelte`),
since sleep-active and breastfeed-active/side screens need the same reactive flag (3 use sites now,
was 1). Today's `+page.svelte` then reads `const online = $derived(isOnline())` instead of keeping
its own local listener effect.

## Task 11 — wire Today

- Sleep quick-action label: `mock.today.sleepingSince ? t().log.sleep.stop : t().today.actions.startSleep`.
  onclick: if not sleeping, `startSleep()` first; then always `goto(resolve('/log/sleep'))`.
- Feed quick-action onclick: `goto(resolve(mock.today.activeBreastfeed ? '/log/feed/breastfeed' : '/log/feed'))`.
- Diaper quick-action onclick: `goto(resolve('/log/diaper'))`.
- Swap the timeline's breastfeed-kind icon from `BottleIcon` to the new `BreastIcon`.
- **Explicitly NOT doing**: adding a "sleeping"/"breastfeeding" hero-card variant to Today itself —
  checked the mockup (grep for "sleeping"/"awake" in the HTML) and confirmed no such Today-screen
  state was ever designed; the README's "reuse the hero card pattern" line refers to the *visual
  style* of the Round 2 active screens, not a live Today variant. Don't invent one.
