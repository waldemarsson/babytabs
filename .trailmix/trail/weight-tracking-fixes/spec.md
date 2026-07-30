---
slug: weight-tracking-fixes
title: Weight tracking fixes & polish
created: 2026-07-30
updated: 2026-07-30
waypoint: discuss
status: approved
document: skipped
---

# Weight tracking fixes & polish — spec

**Problem / why:** `weight-tracking` shipped with its M3 finding accepted as wont-fix — "no browser
runtime was available to execute the render/interaction gates … needs a human click-through before
this ships" (`.trailmix/trail/weight-tracking/review.md`). That click-through has now happened, and
it found what static review could not: **the add-weight and edit-weight screens cannot save at
all.** Three smaller issues came back with it — an unstyled growth icon, a date field that
overflows its screen, and a question about the weight input's keyboard.

The Save defect is the whole point of this trail; the rest is polish riding along.

## Root cause — Save is permanently disabled (the headline bug)

Not a validation quirk. A crash.

Svelte 5's `bind:value` **coerces number-like inputs**: `bind_value` calls `to_number(input.value)`
whenever `input.type` is `number` or `range`
(`frontend/node_modules/svelte/src/internal/client/dom/elements/bindings/input.js:74`, with
`to_number` at `:287` returning `null` for `''` and `+value` otherwise). Both weight screens declare
the bound state as a **string** and then call a string method on it:

| File | Line | Code |
| --- | --- | --- |
| `frontend/src/routes/growth/weight/+page.svelte` | 22, 35 | `let grams = $state('')` … `grams.trim() !== ''` |
| `frontend/src/routes/growth/weight/[weightId]/+page.svelte` | 21, 52 | `let grams = $state('')` … `grams.trim() !== ''` |

Sequence on the add screen:

1. Initial render — `grams` is `''`, `''.trim()` works, `canSave` is `false`, Save renders disabled. Correct.
2. User types `4` — Svelte sets `grams = 4` (a `number`).
3. The `parsedGrams` `$derived` re-runs → `4.trim is not a function` → **`TypeError`**.
4. The error propagates out through the `canSave` derived into the template effect that reads it.
   With no error boundary in the tree, that effect aborts mid-flush.
5. The DOM is never patched. Save keeps the `disabled` attribute it was rendered with in step 1,
   **forever** — no amount of further typing can clear it, because every subsequent flush throws at
   the same place.

The typed digits stay visible because the `<input>`'s own value is browser-managed, which is
exactly what makes this read as "validation is wrong" rather than "the component is dead."

Why it survived review: `bind:value` is typed loosely enough in `svelte/elements` that
`svelte-check` cannot see the string→number coercion, and this repo has no frontend test runner by
choice — so `check` and `lint`, the two standing gates, both pass on the broken code. The
`weight-tracking` review's M1 re-check reasoned carefully about `"3400."` and `"3400.5"` as
*strings* and concluded the guard was sound; the premise was wrong, not the reasoning.

**Consequence for item 4 (past dates):** `measuredOn` is bound to `<input type="date">`, which is
*not* number-like, so it stays a string and `measuredOn.trim()` is fine. The date field is almost
certainly working — it is just unreachable behind a Save button that can never enable. Backend
support for past dates is already proven: `EfEventService.cs:199-202` accepts any `measuredOn` in
`[baby.BirthDate, today]`, and `WeightEndpointsTests.cs` covers both boundaries. Treat "past dates
work" as a verification item, not a fix.

**Same defect, two more call sites.** The identical string-method-on-number-state pattern sits in
the bottle custom-amount fields, where it is masked by the preset buttons being the common path:

- `frontend/src/routes/log/feed/bottle/+page.svelte:21,81` — `customAmount.trim()`
- `frontend/src/routes/log/feed/[eventId]/+page.svelte:21,81` — `customAmount.trim()`

The human chose to fix all four call sites in this batch rather than let two of them resurface as a
separate bug report later.

## In scope

1. **Fix the Save crash** at all four call sites. Model the bound state as what Svelte actually puts
   there — `$state<number | null>(null)` — and drop the string coercion (`parsedGrams` becomes the
   state itself). The existing `Number.isInteger(...) && ... > 0` guard from the `weight-tracking`
   review's M1 fix stays; it is correct, it was just never reachable.
2. **Growth icon background** — the Today header's growth button gets a 36px round background,
   matching the avatar's geometry, filled with `var(--color-sage-tint-bg)`.
3. **Date field overflow** — the `type="date"` input must not extend past the screen's horizontal
   padding on iOS Safari.
4. **Verify past dates** end to end, once Save is reachable.
5. Keep the weight input as `<input type="number" inputmode="numeric">` — see Decisions.

## Out of scope

- **Wheel picker for weight.** Investigated and rejected — see Decisions.
- **A frontend test runner.** Standing decision; `check` + `lint` remain the gates. This trail's
  verification is a device click-through, and the spec says so explicitly rather than pretending
  otherwise.
- **`todayIsoDate()`'s UTC basis.** Both the frontend (`growth/weight/+page.svelte:16-18`) and the
  backend (`EfEventService.cs:199`) compute "today" in UTC, so they agree with each other. In
  Sweden's summer offset (UTC+2) that means between 00:00 and 02:00 local the date picker's `max`
  is yesterday. Consistent, not broken, and untouched here — flagged only so it is a known
  behaviour rather than the next surprise.
- **The hardcoded `rgba(143,184,168,0.18)` tints** in the two weight screens' `SavedConfirmation`
  props, which duplicate `--color-sage-tint-bg` (0.12) at a different alpha. Noted, not changed —
  changing it shifts a visual the human has not asked about.

## Decisions taken

**No native scroll wheel for the weight field.** The premise behind item 2 does not hold: iOS has no
wheel picker for numeric input. `<input type="number">` raises the numeric keypad and nothing else;
the only element iOS Safari renders as a native `UIPickerView`-style wheel is `<select>` (which is
why `type="date"` gets one — it is a compound picker control, not a text field). Getting a wheel
would mean two `<select>`s (kg 0–30, grams 0/10/…/990), which costs the ones digit — a scale
reporting 3465 g could only be entered as 3460 or 3470 — and degrades to plain dropdowns on Android
and desktop anyway. The human chose to keep the numeric input and just fix the crash. Precision and
a one-tap keypad beat a wheel that only one platform renders as a wheel.

**Sage tint over surface-alt for the icon background.** `var(--color-sage-tint-bg)` rather than the
avatar's `var(--color-surface-alt)`. The circle matches the avatar's geometry so the two read as a
paired control cluster, but the sage fill ties the button to the accent colour used throughout
`/growth` — deliberately a touch louder than the avatar next to it.

**Date overflow: primary suspect is `appearance`.** The `.field input` rule already carries every
conventional fix — `width: 100%`, `max-width: 100%`, `min-width: 0`, and `box-sizing: border-box`
globally (`global.css:39-43`) — which reads as someone having already fought this once. The one
remaining lever is WebKit's intrinsic sizing of date inputs, which ignores the author `width` until
`-webkit-appearance`/`appearance` is reset to `none`. That is the fix to try first. Because no
browser runtime is available in this environment, the diagnosis is a hypothesis and AC7 is written
as an observable outcome on device, not as "add this property" — if `appearance: none` alone does
not do it, the fallback is to give the input its own `display: block` and a flex wrapper that is
allowed to shrink. Do not close this AC on inspection.

## Acceptance criteria

- [ ] **AC1** — On `/growth/weight`, typing a weight and picking a date enables Save; tapping it
      POSTs and shows the saved confirmation. (The headline bug.)
- [ ] **AC2** — No `TypeError` reaches the console on either weight screen while typing in the
      weight field, on first keystroke or any subsequent one.
- [ ] **AC3** — On `/growth/weight/[weightId]`, changing *only* the weight enables Save and PATCHes
      `grams`; changing *only* the date enables Save and PATCHes `measuredOn`. Both, in one edit,
      sends both.
- [ ] **AC4** — Clearing the weight field back to empty disables Save again (state is `null`, not
      `NaN`, and the button recovers rather than latching).
- [ ] **AC5** — A non-integer weight (`3400.5`) still cannot be saved — the `weight-tracking` M1
      guarantee holds once the guard is actually reachable.
- [ ] **AC6** — A past date within `[birthDate, today]` saves successfully and lands in the right
      position in the `/growth` chart and list. Dates outside that range remain unpickable.
- [ ] **AC7** — On an iOS device, the date input's right edge sits inside the screen's 22px padding,
      flush with the weight input above it. Nothing extends under the viewport edge.
- [ ] **AC8** — The Today header's growth button renders as a 36px sage-tinted circle, vertically
      centred with the avatar and visually balanced against it. Tapping it still routes to
      `/growth`, and its `aria-label` is unchanged.
- [ ] **AC9** — Bottle custom amount: on both `/log/feed/bottle` and `/log/feed/[eventId]`, typing a
      custom ml value enables Save and saves that amount, with no console error.
- [ ] **AC10** — `npm run check` and `npm run lint` pass.

## Files expected to change

- `frontend/src/routes/growth/weight/+page.svelte` — `grams` state type, `parsedGrams`, date input CSS.
- `frontend/src/routes/growth/weight/[weightId]/+page.svelte` — same, plus the `initialGrams`
  prefill (line 45's `String(parsedGrams)` becomes the number directly).
- `frontend/src/routes/log/feed/bottle/+page.svelte` — `customAmount` state type, `parsedCustomAmount`.
- `frontend/src/routes/log/feed/[eventId]/+page.svelte` — same.
- `frontend/src/routes/+page.svelte` — `.growth-button` style only.

No backend change. No i18n change. No new dependency.

## Verification

`check` and `lint` are necessary but nowhere near sufficient here — they both passed on the broken
code, which is precisely how this shipped. **Every AC except AC10 needs a human click-through**, and
AC7 needs it on a real iOS device rather than a desktop emulator, since the defect is WebKit's
native date-control sizing.

This is the same gap the `weight-tracking` review raised as M3 and the human accepted as wont-fix.
Accepting it a second time would mean shipping the fix for an unverified bug the same way the bug
itself shipped.
