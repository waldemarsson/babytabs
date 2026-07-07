---
slug: settings-account
title: Settings, Account & Household management
created: 2026-07-07
updated: 2026-07-07
waypoint: discuss
status: approved
document: done
---

# Settings, Account & Household management — spec

**Problem / why:** Users have no way to view/edit their profile, manage household membership, or
manage babies outside onboarding. The design handoff (`frontend/design_handoff_babytabs/README.md`
§4) specifies five screens (Settings home, Account, Household, Babies list, Edit baby) that don't
exist yet in the app.

**In scope:**
- Settings home screen: identity row + grouped nav list (Account / Household / Babies).
- Account screen: edit name, view read-only verified email, edit language, edit timezone, log out.
- Household screen: member list (avatar, name, "(you)", join date, Admin pill), admin-only Remove
  action per non-admin row, invite-code card (share + rotate), Leave household, Delete household
  (enabled only for the admin when they're the sole remaining member).
- Babies list screen: card per baby (avatar, name, born date + age, chevron) + "+ Add baby".
- Edit baby screen: name, birth date, avatar color, Save changes, Remove baby.
- Backend: add missing endpoints — baby edit/remove, household member removal, household deletion,
  and persist language + timezone on the user profile (new columns + migration, extended
  `GetMe`/`UpdateMe`).
- New i18n namespace(s) for all copy on these screens (green-field, per design copy).

**Out of scope:**
- Admin transfer UI (explicit "make admin" action) — handled implicitly via auto-promotion, see
  Chosen approach.
- Light theme (app is dark-first only, per existing design tokens).
- Changing/verifying email address (email is magic-link identity, read-only per design).
- Any redesign of the onboarding flow's existing invite-code screen (Household's invite card
  reuses the same visual pattern but is a separate component instance).

**Chosen approach:**
- **Backend + frontend together, one trail.** Missing endpoints (baby edit/remove, member
  removal, household deletion, language/timezone persistence) are built now rather than deferred,
  so the shipped screens have no dead/disabled buttons.
- **Language & timezone persisted server-side.** Add `Language` and `Timezone` (string, IANA
  name) columns to `User`; extend `GetMe`/`UpdateMe` (`PATCH /api/v1/auth/me`) to read/write them.
  Frontend's existing localStorage locale becomes the *initial default* on first load / when
  signed out, but the signed-in source of truth is the server value once loaded (mirrors how
  other apps in this repo treat `me` as authoritative — see `auth.ts` cache pattern).
- **Timezone list from `Intl.supportedValuesOf('timeZone')`** at runtime — no static list to
  maintain.
- **Admin handoff on leave: auto-promote.** When the admin leaves a household with other members
  still present, the remaining member with the earliest `JoinedAt` is promoted to admin
  server-side, atomically with the leave. A household always has exactly one admin whenever it
  has ≥1 member.
- **Removed member's historical events are kept.** `RemoveMember` revokes household membership
  only; it does not touch events they logged. (No domain change needed — events aren't
  cascade-deleted from membership removal today either.)
- **Household deletion gating:** `DELETE /api/v1/households` only succeeds when the caller is
  admin AND the sole remaining member (409/403 otherwise) — matches the design's disabled-button
  helper copy ("Only available when you're the sole member").
- **`GetMe` carries a household summary, so routing guards cost one request, not two.** Extend
  `MeResponse` with `household: { id, memberCount, babyCount } | null`. `guard.ts` derives every
  redirect decision (needs-onboarding → needs-household → needs-baby) from `getMe()` alone;
  `getCurrentHousehold()` is only called by screens that render full household/member/baby detail
  (Household screen, Babies list, Today's active-baby lookup), not for routing. This also lets
  Settings home render its "Household (N members)" / "Babies (N)" nav rows straight off `getMe()`
  with no extra fetch. Backend remains the source of truth either way — the client never decides
  authorization, only navigation; every mutating endpoint re-validates membership/admin/ownership
  server-side regardless of what the client believed from a cached `me`.

**Constraints:**
- Dark theme only; reuse existing design tokens (colors, radii, spacing) from
  `frontend/design_handoff_babytabs/README.md`.
- Danger actions (Log out, Leave household, Remove baby, Remove member, Delete household) render
  as explicit outlined buttons, never plain text links (existing project rule, §"Interactions").
  Delete household is *disabled visually* (not hidden) with helper text when not eligible.
- All new API mutations are CSRF-protected via the existing `csrfFetch` wrapper, matching every
  other mutation in `auth.ts`/`households.ts`/`babies.ts`.
- Follow existing frontend conventions per `frontend/CLAUDE.md` →
  `.github/instructions/frontend.instructions.md`.
- New i18n copy goes under new top-level namespace(s) in `frontend/src/lib/i18n/locales/en.ts`,
  following the existing `Dictionary` structure (see `onboarding`/`today` namespaces).

**Acceptance criteria:**
- [ ] AC1: Settings home renders identity row (avatar + name/email) and three nav rows (Account,
      Household with member count, Babies with count), each navigating to its screen.
- [ ] AC2: Account screen loads the signed-in user's name, email (read-only, "Verified" tag),
      language, and timezone; editing name/language/timezone and pressing "Save changes" persists
      via `PATCH /api/v1/auth/me` and reflects on reload (including in another session/tab, since
      it's server-persisted).
- [ ] AC3: Log out on the Account screen calls the existing `logout()` and redirects to `/login`.
- [ ] AC4: Household screen lists all members (avatar, name, "(you)" on the caller's own row,
      join date, "Admin" pill on the admin's row); non-admin viewers see no Remove actions; the
      admin sees a Remove action on every other member's row.
- [ ] AC5: Admin removing a member succeeds via a new endpoint, immediately reflects in the list,
      and that member's previously-logged events remain visible in the timeline unaffected.
- [ ] AC6: Invite-code card shows the current code with Share and Rotate actions; Rotate updates
      the displayed code without a full page reload.
- [ ] AC7: Leave household works for a non-sole-admin; if the leaver was admin and others remain,
      the earliest-joined remaining member becomes admin (verified via the Household screen after
      leave, from the other member's session).
- [ ] AC8: Delete household button is enabled only when the caller is admin and the sole member;
      otherwise it's rendered disabled with the specified helper text. When enabled and pressed
      (with confirmation), the household and its babies are deleted and the user returns to
      onboarding's household-setup step.
- [ ] AC9: Babies list shows one card per baby (avatar, name, "Born {date} · {age}") plus a
      dashed "+ Add baby" card that opens the existing add-baby flow (or a settings-scoped
      equivalent).
- [ ] AC10: Edit baby screen pre-fills name/birth date/avatar color from the selected baby; Save
      changes persists via a new `PATCH` endpoint; Remove baby deletes via a new `DELETE`
      endpoint and returns to the Babies list.
- [ ] AC11: All copy on these five screens matches the design doc's specified text and comes from
      i18n (no hardcoded strings), consistent with the rest of the app.
- [ ] AC12: A signed-in, onboarded user with a household but zero babies can reach Settings home,
      Account, Household, and Babies list directly (no redirect to `/onboarding/baby`); only
      Edit-baby (which needs a `babyId`) is unreachable until a baby exists.

**Edge cases:**
- Sole member (admin) tries to leave: not allowed (would orphan the household with no member) —
  must delete instead. Leave button disabled or blocked with explanatory copy in this case.
- Non-admin attempts Remove-member or Delete-household directly via API (bypassing disabled UI):
  backend must reject with 403, not just hide the button client-side.
- Timezone/language save while offline: disabled per existing offline patterns (non-timer writes
  are generally allowed elsewhere in the app — Account save behaves like Bottle/Diaper logging:
  not blocked offline, but will surface a network error if the request fails).
- Removing the last baby: Babies list shows just the "+ Add baby" card; no special empty-state
  copy specified in the design — reuse the dashed add-card as the de facto empty state.
- Rotating the invite code while another caregiver is mid-onboarding with the old code: old code
  becomes invalid immediately (existing `RotateInviteCode` behavior, unchanged).

**Affected areas (current code):**
- `backend/BabyTabs.Api/Auth/AuthEndpoints.cs` — extend `GetCurrentUser`/`UpdateName` to
  read/write `Language`/`Timezone`, and to join household membership for the `household` summary
  (id, memberCount, babyCount) on `MeResponse`.
- `backend/BabyTabs.Domain/Auth/User.cs` — add `Language`, `Timezone` columns + EF migration.
- `backend/BabyTabs.Api/Households/HouseholdEndpoints.cs` — add member-remove and household-delete
  routes; expose `JoinedAt` on the `Member` DTO.
- `backend/BabyTabs.Api/Babies/BabyEndpoints.cs` — add `PATCH`/`DELETE` for a baby.
- `backend/BabyTabs.Domain/Households/*` (`Household.cs`, `HouseholdMember.cs`) — no field
  changes expected; admin-reassignment and deletion-gating logic lives in `IHouseholdService`.
- `frontend/src/lib/auth.ts` — extend `MeResponse` (add `id`, `language`, `timezone`, `household`
  summary) and `updateName`-equivalent to a broader `updateMe`.
- `frontend/src/lib/households.ts` — add `removeMember`, `deleteHousehold`; add `joinedAt` to
  `Member`.
- `frontend/src/lib/babies.ts` — add `updateBaby`, `removeBaby`.
- `frontend/src/routes/settings/**` (new), `frontend/src/routes/settings/account/**` (new),
  `frontend/src/routes/settings/household/**` (new), `frontend/src/routes/settings/babies/**`
  (new), `frontend/src/routes/settings/babies/[babyId]/**` (new) — five new screens.
- `frontend/src/lib/i18n/locales/en.ts` — new `settings` namespace tree.
- `frontend/src/lib/components/{Button,TextField,Avatar,Spinner}.svelte` — reused as-is.
- `frontend/src/lib/guard.ts` — add a new `requireOnboardedUser()` (name TBD in plan): signed-in +
  name set + household exists (redirect `/login`/`/onboarding`/`/onboarding/household` same as
  today), but does **not** require `babyCount > 0`. All five settings routes use this instead of
  `requireOnboardedBaby()`, so Settings/Account/Household/Babies are reachable before the user has
  added a baby. (Babies list itself is exactly where they'd add the first one.) Both guards are
  refactored to read only `getMe()`'s new `household` summary for their redirect decisions
  (dropping the `Promise.all([getMe(), getCurrentHousehold()])` pattern) — an internal
  implementation change with no behavior change for the four existing pages that already use
  `requireOnboardedBaby()` (Today, log/sleep, log/feed, log/feed/breastfeed). `requireOnboardedBaby()`
  still returns the actual `HouseholdBaby` object those pages render, so it separately calls
  `getCurrentHousehold()` for that detail once the `getMe()` guard checks pass — one fewer request
  only on the guard-fails-and-redirects path, not on the happy path.

**Open questions:**
- None (all resolved above: backend scope, language/timezone persistence, admin handoff, removed-
  member data, timezone source, pre-baby settings access).
