---
slug: quick-ux-fixes
waypoint: review
status: approved
updated: 2026-07-07
---
All findings below were fixed. Outcomes:
- M1 · fixed · `Button.svelte` now wraps `children` in a `<span class:sr-only={pending}>` (new
  `.sr-only` utility in `global.css`) instead of removing it, so the accessible name survives the
  pending state; `Spinner` renders alongside, not instead of.
- M2 · fixed · same `sr-only`-span pattern applied to the breastfeed page's hand-rolled
  `start-btn`×2 and `switch-btn`.
- M3 · fixed · added `button.pending:disabled { opacity: 0.85; }` to `Button.svelte`, matching
  `QuickActionButton.svelte`'s existing override.
- L1 · fixed · dropped the contradictory `role="status"` from `Spinner.svelte`, kept
  `aria-hidden="true"` (purely decorative now that labels stay in the DOM via M1/M2).
- L2 · fixed · removed the three now-dead i18n keys (`auth.signIn.submitting`,
  `auth.checkEmail.resending`, `onboarding.name.submitting`) from `en.ts`.
- L3 · fixed · added a one-line comment on `Button.svelte`'s `display: flex` explaining it centers
  the pending-state spinner.

Re-verified after fixes: `npm run check` (0 errors), `npm run lint` (clean), `npm run format:check`
(clean), all 9 changed routes still return HTTP 200 with no dev-server compile errors.


Strengths: pending-prop plumbing is clean and consistent — `disabled || pending` correctly
prevents double-submit at both the UI and handler-guard level, per-tile/per-side pending state
(`savingType`, `startingSide`) is reliably reset in `finally` blocks even on error, the two new
feed auto-return `$effect`s exactly mirror the existing diaper pattern (including `clearTimeout`
cleanup and no double-fire risk), the diaper timeout was correctly cut to 1000ms, every replaced
ternary-text call site was fully cleaned up, and all new styling routes through existing design
tokens.

HIGH:
- None found.

MEDIUM:
- M1 · frontend/src/lib/components/Button.svelte:24-29 · `pending` swaps `children` entirely for
  an `aria-hidden` `<Spinner/>` with no fallback label → every `Button`-driven Save/Submit action
  (bottle save, breastfeed finish, sleep stop/save, all `[eventId]` saves, onboarding submits,
  login submit/resend) loses its accessible name for the duration of the network round-trip,
  whereas `QuickActionButton.svelte:24-30` correctly keeps `<span>{label}</span>` visible → add an
  `aria-label` (or visually-hidden text) mirroring the button's own label when `pending`,
  consistent with this codebase's existing icon-only-button pattern (`LogScreenHeader.svelte:14`,
  `+page.svelte:295`).
- M2 · frontend/src/routes/log/feed/breastfeed/+page.svelte:191-230,264-269 · same accessible-name
  loss on the hand-rolled `start-btn`/`switch-btn` elements — content is fully replaced by a bare
  `<Spinner>` with nothing else when `startingSide`/`switchPending` is set → add an `aria-label`
  fallback for these too.
- M3 · frontend/src/lib/components/Button.svelte:57-77 · `.primary:disabled`/`.text:disabled`/
  `.text-muted:disabled` opacity (0.5) applies uniformly to pending and truly-disabled states,
  dimming the spinner to 50% for the majority of Button consumers app-wide → inconsistent with
  `QuickActionButton.svelte:69-71`, which deliberately overrides to `opacity: 0.85` for
  `.pending:disabled` so the spinner stays legible → add an equivalent `.pending` override in
  `Button.svelte`.

LOW:
- L1 · frontend/src/lib/components/Spinner.svelte:15-16 · `role="status"` (implies an announced
  live region) combined with `aria-hidden="true"` (removes it from the accessibility tree
  entirely) is contradictory — pick one; if decorative, drop `role="status"`.
- L2 · frontend/src/lib/i18n/locales/en.ts:28,35,52 · `auth.signIn.submitting`,
  `auth.checkEmail.resending`, `onboarding.name.submitting` are now unused after replacing the
  loading-text ternaries with a spinner (verified via repo-wide grep — no remaining references) —
  worth pruning as a follow-up since there's no lint rule to catch unused dictionary leaves.
- L3 · frontend/src/lib/components/Button.svelte:33-41 · base `<button>` selector changed to
  `display: flex` (from the browser default) to center the spinner; harmless given every current
  consumer sits in a flex column, but flag for future consumers that might expect inline flow.

Spec compliance:
- [x] Spinner component (`size`/`color`, `currentColor` default) — matches icon-component
  conventions.
- [x] `Button.svelte` / `QuickActionButton.svelte` `pending` prop force-disables and swaps content
  (polish gaps: see M1/M3).
- [x] Wired to every listed call site (home sleep-toggle, diaper per-tile, bottle Save, breastfeed
  start×2/switch/finish, sleep Stop, all three `[eventId]` Saves, onboarding×3 submits, login
  submit+resend).
- [x] Loading-text ternaries dropped in favor of static label + spinner (resulting dead i18n keys:
  see L2).
- [x] Bottle/breastfeed 1000ms auto-return `$effect` matching diaper pattern, with cleanup.
- [x] Diaper redirect timeout 2000ms → 1000ms.
- [x] Scope confined to `frontend/src/` — confirmed via `git diff --stat`, no stray files.

Verdict: With fixes — no functional breakage, but the two accessible-name regressions (M1, M2)
and the dimmed-spinner visual inconsistency (M3) are real, easily-fixable gaps against this
codebase's own established a11y/styling conventions and should be addressed before merge.
