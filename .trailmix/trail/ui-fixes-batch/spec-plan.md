---
slug: ui-fixes-batch
title: UI fixes batch
created: 2026-07-08
updated: 2026-07-08
waypoint: spec-plan
status: approved
document: skipped
---

# UI fixes batch

Four small, localized UI bugs. No design decisions — each has an existing working
pattern elsewhere in the app to replicate.

## 1. Breastfeed "choose side" screen missing back button

`frontend/src/routes/log/feed/breastfeed/+page.svelte`, `step === 'side'` view (~line
175) renders no header at all — never imports `LogScreenHeader`.

Fix: add `LogScreenHeader` with `onback` navigating back to the feed-type chooser,
matching the sibling pattern in `log/feed/bottle/+page.svelte` (`handleBack` →
`goto(resolve('/log/feed'))`, header at line ~93).

## 2. Date/time inputs overflow horizontally in edit screens

`frontend/src/routes/log/sleep/[eventId]/+page.svelte` — the two `datetime-local`
inputs (lines 143-150) sit in `.field input` with `width: 100%` but no
`max-width`/`min-width: 0`. `datetime-local`'s internal sub-fields don't reliably
shrink, so it can overflow past the 480px `.screen` on narrow viewports; nothing
clips it since only `html, body` get `overflow-x: hidden` globally.

Same unguarded `input` width pattern (copy-pasted, no shared component) also exists in:
- `frontend/src/routes/log/diaper/[eventId]/+page.svelte` (`.note-field input`, ~246-255)
- `frontend/src/routes/log/feed/[eventId]/+page.svelte` (`.custom-field input`, ~249-258)
- `frontend/src/routes/log/feed/bottle/+page.svelte` (`.custom-field input`, ~220-229)

Fix: add `max-width: 100%; min-width: 0;` (and `box-sizing: border-box`, already
present in some) to the input rule in all four files. Sleep-edit is the only one
with visible breakage today (only `datetime-local` user), but the same defensive
fix goes in all four to stop it recurring.

## 3. Edit confirmation screens missing auto-timeout back-to-Today

Create-flow confirmations (breastfeed, bottle, diaper create, at
`log/feed/breastfeed/+page.svelte` ~164-172, `log/feed/bottle/+page.svelte` ~87-99,
`log/diaper/+page.svelte` ~75-83) all use this pattern:

```svelte
function handleBackToToday() {
	goto(resolve('/'));
}

$effect(() => {
	if (!saved) return;
	const id = setTimeout(handleBackToToday, 1000);
	return () => clearTimeout(id);
});
```

Missing this effect in four places (three named in the bug report, plus sleep-create
which has the same gap):
- `frontend/src/routes/log/sleep/[eventId]/+page.svelte` (edit)
- `frontend/src/routes/log/diaper/[eventId]/+page.svelte` (edit)
- `frontend/src/routes/log/feed/[eventId]/+page.svelte` (bottle edit)
- `frontend/src/routes/log/sleep/+page.svelte` (stop-sleep create confirmation, `step === 'saved'`)

Fix: add the guarded `$effect`+`setTimeout(handleBackToToday, 1000)` to each,
using each screen's existing `handleBack`/equivalent as the redirect target (already
wired to `SavedConfirmation`'s `onBackToToday`).

## 4. Today screen intermittent horizontal overflow

`frontend/src/routes/+page.svelte`, `.timeline-description` (flex: 1 child of the
flex-row `.timeline-row`, lines ~747-751) has no `min-width: 0` / text truncation.
Flex items default to `min-width: auto`, so long descriptions (breastfeed:
`"Breastfed 1h 23m · L28/R17"` is the longest, per `formatEventDescription` in
`lib/format.ts`) can force the row past the screen width. Nothing clips it locally
(only `html, body` get global `overflow-x: hidden`).

Fix: add `min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap;`
to `.timeline-description`.

## Verification
- Manual click-through in browser (dev server) for each of the 4 flows:
  breastfeed side picker back button, sleep edit date field on a narrow viewport,
  each edit-confirmation auto-redirect timing, Today screen with a breastfeed entry
  present at narrow width.
- Existing test suite (if any) should still pass — run before/after.
