---
slug: weight-tracking-fixes
waypoint: review
status: approved
updated: 2026-07-30
findings: H1 M1:fixed M2 L1:wont-fix L2:fixed
---

Reviewed inline by the orchestrator, not by a dispatched `reviewer` agent — this session is
configured not to spawn subagents unasked. Same checklist, but the author reviewed their own
diff; a fresh-eyes pass is still available on request.

Strengths: the root-cause fix is applied uniformly at all four call sites, and an audit of every
`bind:value` in `src/` confirms exactly four number/range inputs exist (`growth/weight/+page.svelte:87`,
`growth/weight/[weightId]/+page.svelte:129`, `log/feed/bottle/+page.svelte:129`,
`log/feed/[eventId]/+page.svelte:160`) — no fifth landmine was missed. Every surviving `.trim()`
in the codebase sits on genuinely-string state (text inputs, `type="date"`, `type="datetime-local"`,
`<select>`), so the class of bug is closed, not just its four instances. Collapsing
`parsedCustomAmount` into `amountToSave` (`log/feed/bottle/+page.svelte:57`) removes an
abstraction whose only job was un-stringing the input — correct call, and behaviour is identical
including the `customOpen` guard. The `gramsToSave` local (`growth/weight/+page.svelte:43`) is
load-bearing, not ceremony: it preserves the null-narrowing across the `await` and is what the
PATCH diff compares against. The explanatory comments on all four state declarations are the right
mitigation for a regression `svelte-check` provably cannot catch.

HIGH:
- H1 · whole diff · **AC1–AC9 are unverified.** No browser runtime exists in this environment
  (probed for `playwright`, `puppeteer`, `chrome`, `chromium` — none present), so the only gates
  run were `check`, `lint`, and `prettier`. Those three gates passed on the *broken* code too —
  that is precisely how this bug shipped, and the `weight-tracking` review already logged this
  gap as M3 and had it accepted as wont-fix. Accepting it a second time ships the fix on exactly
  the evidence that failed last time. → Fix: human click-through per the spec's Verification
  section, with AC7 on a real iOS device. This is a process gate, not a code change.

MEDIUM:
- M1 · `log/feed/bottle/+page.svelte:57`, `log/feed/[eventId]/+page.svelte:82` · The bottle custom
  amount has **no integer guard** — `amountToSave` checks only `customAmount > 0`, while the two
  weight screens correctly require `Number.isInteger(grams)`. The backend takes `int amountMl`
  (`EfEventService.cs:146`), so a decimal entry fails JSON binding and returns a 400 instead of a
  cleanly-disabled Save. Not a regression (the old `Number("12.5")` path produced the same value),
  but the custom field was itself dead until this trail — it is only now reachable, so a latent
  gap becomes a live one. Mitigating: `inputmode="numeric"` gives no decimal key on iOS, so this
  is mostly a desktop/Android path. → Fix: add `Number.isInteger(customAmount) &&` to
  `amountToSave` in both files, mirroring the weight screens.
- M2 · `growth/weight/+page.svelte:157`, `growth/weight/[weightId]/+page.svelte:167` · The AC7 fix
  is the spec's *hypothesis*, applied unverified. Two open risks: (a) `appearance: none` may not
  be sufficient, in which case the spec's fallback is a shrinkable flex wrapper; (b) in some
  Chrome versions `appearance: none` on `input[type='date']` also hides the calendar-picker
  indicator, which would be a desktop regression traded for a mobile fix. Scoping the rule to
  `[type='date']` correctly spares the number inputs their steppers, so the blast radius is
  contained. → Fix: confirm on device *and* glance at desktop Chrome before closing AC7. Do not
  close this on inspection — the spec says so explicitly.

LOW:
- L1 · `+page.svelte:385` · The growth icon still renders `color="var(--color-text-secondary)"`
  on the new sage tint. The spec's stated intent for the tint was to "tie the button to the accent
  colour used throughout `/growth`", which arguably wants the glyph in sage too; grey-on-sage may
  read muddy. Not specified either way in AC8 — a visual call for the human, best made while
  looking at it.
- L2 · `growth/weight/[weightId]/+page.svelte:60-72` · Save is enabled on load with no edits made,
  and submitting then sends an empty PATCH body (`request` stays `{}`). Fully pre-existing and
  untouched by this diff — noted only because AC3 exercises this exact diffing logic, so it will
  be in front of the tester anyway.

Note (not a finding): on both *edit* screens the bug's blast radius was narrower than the add
screens — the prefill wrote a string (`String(parsedGrams)`, `String(parsedAmount)`), so those
screens worked until the user actually typed in the number field. A tester who only changed the
date would have seen no failure. Worth knowing when reproducing.

Spec compliance:
- [ ] AC1 add-weight Save enables and POSTs — unverified, no browser runtime
- [ ] AC2 no TypeError while typing — unverified; the throwing call is gone by inspection
- [ ] AC3 edit-weight PATCHes grams / measuredOn / both — unverified; diff logic reads correct
- [ ] AC4 clearing weight re-disables Save — unverified; `null` state makes this correct by construction
- [ ] AC5 non-integer weight still blocked — unverified; `Number.isInteger` guard intact and now reachable
- [ ] AC6 past dates save and land correctly — unverified frontend; backend covered by `WeightEndpointsTests`
- [ ] AC7 date input inside screen padding on iOS — unverified, and see M2
- [ ] AC8 36px sage circle, balanced with avatar — unverified, and see L1
- [ ] AC9 bottle custom amount saves — unverified, and see M1
- [x] AC10 `check` + `lint` pass — `npm run check` → 247 files, 0 errors, 0 warnings;
      `npm run lint` → exit 0; `npx prettier --check .` → clean

Verdict: With fixes — the code is correct by inspection and the bug class is provably closed
repo-wide, but H1 means nothing here is *demonstrated*, and this trail exists because inspection
was trusted once already.

## Re-review (2026-07-30)

Human selected M1 and L2. Same caveat as the original pass — checked inline by the author, not by
an independent reviewer.

- M1 · held — `Number.isInteger(customAmount)` added to `amountToSave` in
  `log/feed/bottle/+page.svelte:55` and `log/feed/[eventId]/+page.svelte:80`, matching the weight
  screens' guard. A decimal now falls through to `selectedAmount`, which `openCustom()` has already
  nulled, so Save disables cleanly instead of round-tripping a 400. The edit screen's prefill can't
  trip the new guard: `parsedAmount` originates from an `int amountMl`, so it is always integral.
- L2 · held — `dirty` (`growth/weight/[weightId]/+page.svelte:55`) gates `canSave`, so Save is
  disabled on load and re-disables if an edit is reverted. The empty-`{}` PATCH is now unreachable.
  This does not weaken AC3: changing either field alone, or both, still enables Save and still
  sends exactly the changed keys.
- No new findings. One deliberate supporting change: `initialGrams`/`initialMeasuredOn` became
  `$state` (`:25-26`) because a `$derived` cannot track plain `let`s. This matches the sibling
  bottle-edit screen, which already declares `initialAmount = $state(0)`. Both are still written
  only inside the load effect.
- H1, M2, L1 not re-litigated — H1 and M2 need the device, L1 is a visual call.

Gates re-run fresh after the fixes: `npm run check` → 247 files, 0 errors, 0 warnings ·
`npm run lint` → exit 0 · `npx prettier --check .` → clean.

Verdict: With fixes — M1 and L2 are closed in code; H1 (and M2 within it) still gates the ship,
unchanged.
