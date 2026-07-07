---
slug: settings-account
waypoint: review
status: approved
updated: 2026-07-07
---

# Review: settings-account trail

**Strengths:** Backend authorization is genuinely solid — every new mutating endpoint (leave, remove-member, delete-household, update/remove-baby) re-validates membership/admin/ownership server-side independent of client state, the admin auto-promotion and household-deletion cascade are correct and exercised by targeted tests (`RemoveMemberAsync_Should_RemoveMember_ButKeepTheirLoggedEvents`, `LeaveHouseholdAsync_Should_PromoteEarliestJoinedRemainingMember_When_AdminLeaves`, `DeleteHouseholdAsync_Should_CascadeDeleteBabies_When_AdminIsSoleMember`), all 227 backend tests and `npm run check`/`npm run lint` pass clean, and the `BabyForm.svelte` extraction is behavior-preserving for the onboarding Add-baby flow.

## HIGH
None found.

## MEDIUM

- **M1 · `frontend/src/routes/settings/household/+page.svelte:174,227,249` and `settings/babies/[babyId]/+page.svelte:107`** · Confirmation step for Remove-member/Leave/Delete-household/Remove-baby never renders any explanatory prompt text → the app's established two-tap destructive-confirm pattern elsewhere (`today.timeline.confirmDeletePrompt`, e.g. "Delete this event?", rendered in `frontend/src/routes/+page.svelte:453`) shows the user what they're about to do; here the second tap just repeats the same button label ("Remove"/"Leave household"/"Delete household") with a Cancel button next to it, no prompt. This is also **dead code**: `settings.household.removeConfirmPrompt`, `leaveConfirmPrompt`, `deleteConfirmPrompt` (`frontend/src/lib/i18n/locales/en.ts:238,243,247`) and `settings.editBaby.removeConfirmPrompt` (`en.ts:262`) are all defined but never referenced anywhere → these were clearly intended to be wired in (parameterized with the member's name, no less) and were dropped. Fix: render the prompt text in the inline-confirm blocks, or remove the unused keys if the two-tap-without-prompt pattern was a deliberate late change.
- **M2 · `backend/BabyTabs.Api/Auth/AuthEndpoints.cs:142-152`** · `UpdateMeAsync` validates only `request.Name`; `Language`/`Timezone` are persisted verbatim (trimmed) with no validation → an empty string or garbage value can be written via the whole-profile-replace endpoint (the `IsRequired()` EF constraint only blocks `NULL`, not `""`), contradicting the design principle that the backend is the sole authority on validation — a non-browser client (or a future picker bug) can silently store `language: ""` or an invalid IANA zone. Fix: validate `Language` is one of the registered locales and `Timezone` is a value from `TimeZoneInfo`/an accepted IANA-name check, returning the same `ValidationException.ForField` pattern used for `name`.

## LOW

- **L1 · `frontend/src/lib/guard.ts:66-67`** · `requireOnboardedBaby()`'s second-stage `getCurrentHousehold()` call, if it unexpectedly returns `null` (e.g. a race where the household is deleted between the `getMe()` summary check and this fetch), silently returns `null` with no redirect — the pre-refactor code always redirected to `/onboarding/household` when `household` was null. Extremely unlikely in practice but a behavior change from the documented "any fetch failure redirects to `/login`" contract. Fix: treat a null `getCurrentHousehold()` result here the same as a caught exception (redirect to `/login` or `/onboarding/household`).
- **L2 · `frontend/src/routes/settings/household/+page.svelte:174,227,249`, `settings/babies/[babyId]/+page.svelte:107` vs `settings/babies/+page.svelte:141`** · Two different i18n keys are used for the same "Cancel" affordance across sibling screens in this same trail — `today.timeline.cancelDelete` in Household/Edit-baby vs. the newly-added `common.cancel` in Babies-list. Both render `"Cancel"` today, but they're separate strings a future translator/i18n change could drift apart on. Fix: standardize on `common.cancel` (which this trail itself introduced) across all four confirm-cancel usages.
- **L3 · `frontend/src/lib/format.ts:99-109`** · `formatBabyAge` parses `birthDate` as UTC-midnight but diffs against a local-time `now`; for users west of UTC (e.g. UTC-8), a baby born "today" can show a 1-day-older age (or vice versa east of UTC) depending on time of day. Minor cosmetic drift for the age badge on Babies list, not the account's persisted `Timezone` field.
- **L4 (nice to have) · `frontend/src/routes/settings/account/+page.svelte:105-130`** · Language/Timezone are plain inline `<select>`s rather than the design handoff's "value + chevron, opens picker" pattern (`design_handoff_babytabs/README.md:103`). Functionally equivalent and not called out as a required deviation in spec/plan, but worth flagging as a design-fidelity gap if pixel-parity with the handoff matters for this trail.

## Spec-compliance checklist (AC1–AC12)

- [x] AC1 — Settings home identity row + 3 nav rows, single `getMe()` call (`settings/+page.svelte`).
- [x] AC2 — Account loads name/email/language/timezone; Save persists via `PATCH /auth/me`; server-persisted (verified via `Me_Should_ReturnHouseholdSummary...` and `UpdateProfileAsync` tests).
- [x] AC3 — Log out calls `logout()` + redirects to `/login` (`settings/account/+page.svelte:71-74`).
- [x] AC4 — Member list with avatar/name/"(you)"/join date/Admin pill; Remove only rendered `{#if isAdmin}` per non-admin row.
- [x] AC5 — `RemoveMemberAsync` admin-gated, member's events proven to survive (`RemoveMemberAsync_Should_RemoveMember_ButKeepTheirLoggedEvents`).
- [x] AC6 — Invite card with Share/Rotate, updates in place without reload (`handleRotate`).
- [x] AC7 — Leave with auto-promotion of earliest-`JoinedAt` member, verified end-to-end (`Leave_Should_ReturnConflict_ForSoleMember_AndSucceed_WhenOthersRemain`).
- [x] AC8 — Delete gated to admin+sole-member both client (`canDelete` derived) and server (`ConflictException`/`ForbiddenException`); redirects to `/onboarding/household`.
- [x] AC9 — Babies list card + dashed "+ Add baby" inline form (sound deviation from routing to `/onboarding/baby`, which would redirect away).
- [x] AC10 — Edit baby pre-fills via `BabyForm`; Save/Remove wired to `updateBaby`/`removeBaby`.
- [With fixes] AC11 — All copy is i18n-sourced (no hardcoded strings found), but see M1: several purpose-built i18n strings for confirmation prompts are dead/unused, meaning the intended copy for those moments never ships.
- [x] AC12 — `requireOnboardedUser()` correctly drops the baby-count check while still gating on household existence; verified via `svelte-check` and code inspection of `guard.ts`.

## Verdict

**Ready to proceed? With fixes.** No HIGH-severity issues — authorization, cascade-delete, CSRF, and the guard refactor are all correct and well-tested. M1 (missing confirmation copy / dead i18n strings) should be fixed before shipping since it's a real, visible UX gap on every destructive action across three screens; M2 (unvalidated language/timezone) is a quick, low-risk hardening fix consistent with the codebase's existing validation conventions. The LOW items are optional polish.

## Fix loop outcome (2026-07-07)

- M1 — fixed: confirmation prompts wired into all four destructive-confirm blocks (Household: remove/leave/delete; Edit baby: remove), using the previously-dead i18n keys.
- M2 — fixed, then reworked per human feedback: `UpdateMeAsync` validates `Language` against a config-bound `SupportedLanguagesOptions.Languages` list (new `BabyTabs.Api/Options/SupportedLanguagesOptions.cs`, registered via the existing `AddAndValidateOptions<T>` helper and injected as `IOptions<SupportedLanguagesOptions>`, default `["en"]` in `appsettings.json`) instead of a hardcoded constant — matches the existing `MagicLinkRateLimitOptions` pattern, so adding a locale is a config change, not a redeploy. `Timezone` validated via `TimeZoneInfo.TryFindSystemTimeZoneById`, both returning the existing `ValidationException.ForField` shape. Two new tests added.
- L1 — fixed: `requireOnboardedBaby()`'s null `getCurrentHousehold()` case now redirects to `/onboarding/household` instead of silently returning null.
- L2 — fixed (side effect of M1): all four confirm-cancel buttons standardized on `common.cancel`.
- L3 — fixed: `formatBabyAge` now diffs UTC-midnight-normalized dates on both sides, removing the timezone-offset drift.
- L4 — deliberately skipped: plain `<select>`s left as-is; reworking into a picker modal was judged disproportionate scope for a fix-loop pass.

Re-verified fresh after fixes: `dotnet test` (backend) → 229/229 passed. `npm run check` → 234 files, 0 errors. `npm run lint` / `npm run format:check` → clean.
