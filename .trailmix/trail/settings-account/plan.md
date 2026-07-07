---
slug: settings-account
waypoint: plan
status: approved
updated: 2026-07-07
---

# Plan: Settings, Account & Household management

**Goal:** Ship the five settings screens (Settings home, Account, Household, Babies list, Edit
baby) from `design_handoff_babytabs/README.md` §4, backed by new endpoints for baby edit/remove,
household member removal/leave/deletion, and server-persisted language/timezone.

**Architecture:** Backend follows the existing `Result<T>`/`DomainException` pattern verbatim —
new methods added to `IHouseholdService`/`EfHouseholdService` and `IUserService`/`EfUserService`,
new routes added to the existing `HouseholdEndpoints`/`BabyEndpoints`/`AuthEndpoints` static
classes. `GetMe` gains a `household` summary field so `guard.ts` can make every routing decision
from one request. Frontend screens are plain `+page.svelte` files with imperative `$effect`-driven
loading (no `+page.ts`/load functions — this app is `ssr = false` throughout), matching every
existing route.

## Global constraints
(copied verbatim from `spec.md` — every task inherits these)
- Dark theme only; reuse existing tokens in `frontend/src/lib/styles/global.css`.
- Danger actions (Log out, Leave household, Remove baby, Remove member, Delete household) render
  as explicit outlined buttons, never plain text links. Delete household is disabled (not hidden)
  with helper text when the caller isn't the sole member.
- All new mutations go through `csrfFetch` (CSRF-protected), matching `auth.ts`/`households.ts`/
  `babies.ts`.
- New i18n copy lives under new top-level namespaces in `frontend/src/lib/i18n/locales/en.ts`,
  following the existing `Dictionary` shape.
- The backend is the sole authority on permissions — every mutating endpoint re-validates
  membership/admin/ownership itself; the client's cached `me`/`household` never gates an action,
  only navigation.

## File structure

**Backend:**
- `backend/BabyTabs.Domain/Auth/User.cs` — Modify — add `Language` (`string`, default `"en"`),
  `Timezone` (`string`, default `"UTC"`).
- `backend/BabyTabs.Infrastructure/Persistence/AppDbContext.cs` — Modify — `OnModelCreating`:
  column defaults for the two new `User` fields.
- `backend/BabyTabs.Infrastructure/Migrations/*` — Create — new migration adding the two columns
  with defaults (backfills existing rows).
- `backend/BabyTabs.Domain/Auth/IUserService.cs` / `EfUserService.cs` — Modify — replace
  `UpdateNameAsync` with `UpdateProfileAsync` (name+language+timezone together).
- `backend/BabyTabs.Domain/Households/IHouseholdService.cs` / `EfHouseholdService.cs` — Modify —
  add `GetHouseholdSummaryAsync`, `LeaveHouseholdAsync`, `RemoveMemberAsync`,
  `DeleteHouseholdAsync`, `UpdateBabyAsync`, `RemoveBabyAsync`; add `JoinedAt` to `MemberRecord`.
- `backend/BabyTabs.Api/Auth/AuthEndpoints.cs` — Modify — extend `MeResponse`/`UpdateMeRequest`;
  shared response-assembly helper calling `IHouseholdService.GetHouseholdSummaryAsync`.
- `backend/BabyTabs.Api/Households/HouseholdEndpoints.cs` — Modify — add `POST /leave`,
  `DELETE /members/{userId:guid}`, `DELETE /` routes; extend `MemberResponse` with `JoinedAt`.
- `backend/BabyTabs.Api/Babies/BabyEndpoints.cs` — Modify — add `PATCH /{babyId:guid}`,
  `DELETE /{babyId:guid}`.
- `backend/BabyTabs.Api.IntegrationTests/{HouseholdServiceTests,HouseholdEndpointsTests,
  BabyEndpointsTests,AuthEndpointsTests}.cs` — Modify/Create — cover every new method/route.

**Frontend:**
- `frontend/src/lib/auth.ts` — Modify — extend `MeResponse`; replace `updateName` with
  `updateMe(name, language, timezone)`.
- `frontend/src/lib/households.ts` — Modify — add `joinedAt` to `Member`; add `leaveHousehold`,
  `removeMember`, `deleteHousehold`.
- `frontend/src/lib/babies.ts` — Modify — add `updateBaby`, `removeBaby`.
- `frontend/src/lib/guard.ts` — Modify — `requireOnboardedBaby()` reads the new `household`
  summary off `getMe()` instead of a parallel `getCurrentHousehold()` call; add
  `requireOnboardedUser()` (same checks, no baby-count requirement) for the five settings routes.
- `frontend/src/lib/components/Button.svelte` — Modify — add a `danger` variant (outlined,
  `--color-danger*` tokens) for every danger action across these screens.
- `frontend/src/lib/components/BabyForm.svelte` — Create — extracted from
  `onboarding/baby/+page.svelte`'s inline form (name field, segmented birth-date selects, avatar
  swatch row); takes initial values + submit handler as props.
- `frontend/src/routes/onboarding/baby/+page.svelte` — Modify — use `BabyForm.svelte` instead of
  its inline markup (behavior unchanged).
- `frontend/src/routes/onboarding/+page.svelte` — Modify — the first-login name step now calls
  `updateMe(name, getLocale(), Intl.DateTimeFormat().resolvedOptions().timeZone)` instead of
  `updateName(name)`, since `UpdateMeRequest` always carries all three fields.
- `frontend/src/routes/settings/+page.svelte` — Create — Settings home.
- `frontend/src/routes/settings/account/+page.svelte` — Create — Account screen.
- `frontend/src/routes/settings/household/+page.svelte` — Create — Household screen.
- `frontend/src/routes/settings/babies/+page.svelte` — Create — Babies list.
- `frontend/src/routes/settings/babies/[babyId]/+page.svelte` — Create — Edit baby (uses
  `BabyForm.svelte`).
- `frontend/src/lib/i18n/locales/en.ts` — Modify — new `settings: { home, account, household,
  babies, editBaby }` namespace tree.

## Public contracts (keep stable across tasks)

Backend (`BabyTabs.Domain`):
- `IHouseholdService.GetHouseholdSummaryAsync(Guid userId, CancellationToken ct = default): Task<HouseholdSummary?>` — `HouseholdSummary(Guid Id, int MemberCount, int BabyCount)`; `null` when the user has no household.
- `IHouseholdService.LeaveHouseholdAsync(Guid userId, CancellationToken ct = default): Task<Result<bool>>` — `NotFoundException` (no household), `ConflictException` (sole member — must delete instead). Auto-promotes the earliest-`JoinedAt` remaining member to admin when the leaver was admin and others remain.
- `IHouseholdService.RemoveMemberAsync(Guid adminUserId, Guid targetUserId, CancellationToken ct = default): Task<Result<bool>>` — `ForbiddenException` (caller not admin), `NotFoundException` (target not a member), `ConflictException` (target == caller — use Leave instead).
- `IHouseholdService.DeleteHouseholdAsync(Guid userId, CancellationToken ct = default): Task<Result<bool>>` — `ForbiddenException` (not admin), `ConflictException` (not sole member). Cascades: babies + membership + household.
- `IHouseholdService.UpdateBabyAsync(Guid userId, Guid babyId, string name, DateOnly birthDate, AvatarColor avatarColor, CancellationToken ct = default): Task<Result<BabyRecord>>` — same membership check as `GetBabyAsync`.
- `IHouseholdService.RemoveBabyAsync(Guid userId, Guid babyId, CancellationToken ct = default): Task<Result<bool>>` — same membership check as `GetBabyAsync`.
- `MemberRecord(Guid UserId, string? Name, bool IsAdmin, DateTimeOffset JoinedAt)` — `JoinedAt` added.
- `IUserService.UpdateProfileAsync(Guid userId, string name, string language, string timezone, CancellationToken ct = default): Task<Result<User>>` — replaces `UpdateNameAsync`.

Backend (`BabyTabs.Api`, wire types):
- `MeResponse(Guid Id, string Email, string? Name, string Language, string Timezone, HouseholdSummaryResponse? Household)`; `HouseholdSummaryResponse(Guid Id, int MemberCount, int BabyCount)`.
- `UpdateMeRequest(string Name, string Language, string Timezone)`.
- `MemberResponse(Guid UserId, string? Name, bool IsAdmin, DateTimeOffset JoinedAt)`.
- Routes: `POST /api/v1/households/leave`, `DELETE /api/v1/households/members/{userId:guid}`, `DELETE /api/v1/households`, `PATCH /api/v1/babies/{babyId:guid}`, `DELETE /api/v1/babies/{babyId:guid}`.

Frontend (`frontend/src/lib`):
- `auth.ts`: `interface MeResponse { id: string; email: string; name: string | null; language: string; timezone: string; household: { id: string; memberCount: number; babyCount: number } | null }`; `updateMe(name: string, language: string, timezone: string): Promise<MeResponse>`.
- `households.ts`: `interface Member { userId: string; name: string | null; isAdmin: boolean; joinedAt: string }`; `leaveHousehold(): Promise<void>`; `removeMember(userId: string): Promise<void>`; `deleteHousehold(): Promise<void>`.
- `babies.ts`: `updateBaby(babyId: string, name: string, birthDate: string, avatarColor: AvatarColor): Promise<HouseholdBaby>`; `removeBaby(babyId: string): Promise<void>`.
- `guard.ts`: `requireOnboardedUser(): Promise<{ householdId: string } | null>` — same redirect ladder as `requireOnboardedBaby()` minus the baby-count check.
- `Button.svelte`: `variant?: 'primary' | 'text' | 'text-muted' | 'danger'`.
- `BabyForm.svelte`: `{ name: string; birthDate: string; avatarColor: AvatarColor; onSubmit: (values: { name: string; birthDate: string; avatarColor: AvatarColor }) => void; submitLabel: string; pending: boolean }` (bindable form state owned by the parent page, `BabyForm` renders fields + swatches only).

## Tasks

### T1: User profile fields — language & timezone persistence
**Files:** Modify — `User.cs`, `AppDbContext.cs`; Create — migration; Modify — `IUserService.cs`,
`EfUserService.cs`, `AuthEndpoints.cs`; Modify/Create — `AuthEndpointsTests.cs`.
**Deliverable:** `GET/PATCH /api/v1/auth/me` read/write `language`/`timezone` alongside `name`,
and `GET /api/v1/auth/me` returns `id` and a `household` summary (`null` pre-household).
**Contract:** `IUserService.UpdateProfileAsync`; `MeResponse`/`UpdateMeRequest` as above;
`IHouseholdService.GetHouseholdSummaryAsync`.
**Behaviors to cover with tests:** existing rows backfill to `en`/`UTC` after migration;
`UpdateProfileAsync` persists all three fields; `Me` returns `household: null` for a
just-registered user and the correct counts once a household/babies exist; validation error on
blank `name`.
**Gate:** `dotnet ef migrations add AddUserProfileFields --project backend/BabyTabs.Infrastructure --startup-project backend/BabyTabs.Api` succeeds; `dotnet test` (from `backend/`) green.

### T2: Household admin actions — leave, remove member, delete
**Files:** Modify — `IHouseholdService.cs`, `EfHouseholdService.cs`, `HouseholdEndpoints.cs`;
Modify/Create — `HouseholdServiceTests.cs`, `HouseholdEndpointsTests.cs`.
**Deliverable:** `POST /leave`, `DELETE /members/{userId}`, `DELETE /` work end-to-end with the
gating/auto-promotion rules from `spec.md`; `MemberResponse` carries `joinedAt`.
**Contract:** `LeaveHouseholdAsync`, `RemoveMemberAsync`, `DeleteHouseholdAsync` as specified above.
**Behaviors to cover with tests:** sole-member leave → `ConflictException`; admin leaves with
others present → earliest-joined member becomes admin, verified via a follow-up
`GetCurrentHouseholdAsync`; non-admin calling remove/delete → `ForbiddenException`; removing a
member doesn't touch their logged events (assert an existing event row survives, e.g. via
`EventRepository`/direct `AppDbContext` query in the test); delete succeeds only when
admin+sole-member, cascades babies.
**Gate:** `dotnet test` green.

### T3: Baby edit & remove
**Files:** Modify — `IHouseholdService.cs`, `EfHouseholdService.cs`, `BabyEndpoints.cs`;
Modify/Create — `BabyEndpointsTests.cs`.
**Deliverable:** `PATCH /babies/{babyId}` and `DELETE /babies/{babyId}` work, gated by the same
household-membership check as `GetBabyAsync`.
**Contract:** `UpdateBabyAsync`, `RemoveBabyAsync` as specified above.
**Behaviors to cover with tests:** happy-path update of all three fields; non-member →
`ForbiddenException`; unknown `babyId` → `NotFoundException`; remove then `GetBabyAsync` on the
same id → `NotFoundException`.
**Gate:** `dotnet test` green.

### T4: Frontend API clients + guard consolidation
**Files:** Modify — `auth.ts`, `households.ts`, `babies.ts`, `guard.ts`, `Button.svelte`.
**Deliverable:** every new backend contract from T1–T3 has a typed client function; both guards
derive routing purely from `getMe()`; `Button` supports `variant="danger"`.
**Contract:** frontend contracts listed above.
**Behaviors to cover with tests:** N/A (no frontend test runner in this repo — covered by
`svelte-check` typing the new call sites correctly, plus manual verification in T5–T8's gates).
**Gate:** `npm run check` (frontend/) green; `npm run lint` green.

### T5: Settings home screen
**Files:** Create — `settings/+page.svelte`; Modify — `en.ts` (`settings.home` namespace).
**Deliverable:** identity row (avatar + name/email) + Account/Household/Babies nav rows sourced
from a single `getMe()` call (member/baby counts from its `household` summary).
**Behaviors to cover with tests:** renders counts correctly; renders "0 babies" pre-baby without
redirecting (uses `requireOnboardedUser()`).
**Gate:** `npm run check` green; manual click-through in dev server (`npm run dev`) for AC1, AC12.

### T6: Account screen
**Files:** Create — `settings/account/+page.svelte`; Modify — `en.ts` (`settings.account`).
**Deliverable:** name/email/language/timezone form + Save changes + Log out, per AC2/AC3.
Timezone options from `Intl.supportedValuesOf('timeZone')`; language options from the registered
`locales` keys in `i18n/state.svelte.ts`.
**Behaviors to cover with tests:** loads current values; Save persists via `updateMe` and
reflects after reload; Log out calls `logout()` and redirects to `/login`; network error on save
surfaces inline (matches existing onboarding error-banner pattern), not blocked offline.
**Gate:** `npm run check` green; manual verification of AC2/AC3 in dev server (edit + reload +
confirm from a second browser profile that persistence is server-side, not local).

### T7: Household screen
**Files:** Create — `settings/household/+page.svelte`; Modify — `en.ts` (`settings.household`).
**Deliverable:** member list (avatar, name, "(you)", join date, Admin pill), admin-only Remove
per row, invite-code card (share/rotate, reusing `onboarding/invite`'s copy/share logic inline),
Leave (disabled + explanatory copy when sole member), Delete (disabled + helper text unless
admin+sole member).
**Behaviors to cover with tests:** non-admin sees no Remove actions; admin sees Remove on every
other row; Leave/Delete enablement matches the gating rules; Rotate updates the code without a
full reload.
**Gate:** `npm run check` green; manual verification of AC4–AC8 in dev server with two signed-in
sessions (two browser profiles) to exercise remove/leave/admin-handoff end-to-end.

### T8: Babies list & Edit baby screens
**Files:** Create — `settings/babies/+page.svelte`, `settings/babies/[babyId]/+page.svelte`,
`BabyForm.svelte`; Modify — `onboarding/baby/+page.svelte` (use `BabyForm`), `en.ts`
(`settings.babies`, `settings.editBaby`).
**Deliverable:** Babies list (card per baby + dashed add-card) and Edit baby (pre-filled
`BabyForm` + Save + Remove), per AC9/AC10; onboarding's Add-baby step visually unchanged after
the `BabyForm` extraction.
**Behaviors to cover with tests:** Babies list reachable with zero babies (AC12); Edit baby
pre-fills correctly; Save persists via `updateBaby`; Remove deletes via `removeBaby` and returns
to the list; onboarding's Add-baby flow still works unchanged (regression check).
**Gate:** `npm run check` green; manual verification of AC9/AC10/AC12 plus a manual re-run of the
existing onboarding Add-baby flow to confirm no regression from the `BabyForm` extraction.

## Tests
- AC1 → T5
- AC2 → T1, T4, T6
- AC3 → T6
- AC4 → T2, T7
- AC5 → T2, T7
- AC6 → T7 (existing `rotateInviteCode` endpoint, no backend change)
- AC7 → T2, T7
- AC8 → T2, T7
- AC9 → T8
- AC10 → T3, T8
- AC11 → T5, T6, T7, T8 (i18n copy review across all four)
- AC12 → T4, T5, T6, T7, T8

## Risks / trade-offs
- **`UpdateMeRequest` requires all three fields (name/language/timezone) on every save**, not a
  partial patch — simpler backend (no merge-null semantics) at the cost of touching one existing
  call site (`onboarding/+page.svelte`'s name step) to supply locale/timezone defaults there. Low
  risk: it's one call site, and the values it sends (`getLocale()`, browser `Intl` timezone) are
  exactly the "initial default" the spec already calls for.
- **`BabyForm.svelte` extraction touches the working onboarding Add-baby flow.** Mitigated by
  keeping the extraction markup/behavior-preserving (props mirror the existing local `$state`)
  and by T8's explicit regression check of that flow.
- **No automated frontend test runner exists in this repo** (only `svelte-check` + manual
  verification) — consistent with how `quick-ux-fixes` and prior UI trails validated frontend
  work; not a gap introduced by this plan.
- **Household deletion cascade** (babies + memberships) relies on `DbContext.SaveChangesAsync`
  ordering rather than DB-level `ON DELETE CASCADE` (matching this schema's existing lack of FK
  cascade config) — `DeleteHouseholdAsync`'s implementation must explicitly remove babies and the
  membership row before the household row in the right order to avoid an FK violation.

## Open questions
- None
