---
slug: not-found-over-forbidden
title: 404 over 403 for non-member access
created: 2026-07-30
updated: 2026-07-30
waypoint: discuss
status: draft
document: pending
---

# 404 over 403 for non-member access — spec

> **Seed, not a finished spec.** Opened from the `weight-tracking` trail (see its *Decisions
> taken → Status codes*), which deliberately left this out of scope. The problem statement and the
> survey below are settled; the **open questions at the bottom are not**. Resume at the discuss
> waypoint and answer them before planning.

**Problem / why:** a caller who is authenticated but outside a baby's household currently gets
**403** — which confirms the baby exists. A caller probing `babyId`s can tell a real id from a fake
one by the status code alone: 403 means real, 404 means not. The same holds for the
household-scoped reads. Returning **404** for both cases collapses that distinction, so a
non-member learns nothing from probing.

The leak is small — `babyId` is a v4 GUID, so probing is not a practical attack — and it is the
standard trade of a clearer error for a quieter one. This is a deliberate posture change, not a
bug fix.

**The survey (verified 2026-07-30):**

*Membership-based 403s — the four sites in scope:*
- `backend/BabyTabs.Infrastructure/Events/EfEventService.cs:627` — `ResolveAuthorizedBabyAsync`,
  which every `IEventService` method routes through.
- `backend/BabyTabs.Infrastructure/Households/EfHouseholdService.cs:186`, `:324`, `:349` — the same
  `"You are not a member of this baby's household."` check, duplicated per call site.

*Role-based 403s — a different thing, and probably out of scope:*
- `EfHouseholdService.cs:123` (rotate invite code), `:256` (remove a member), `:287` (delete the
  household). Here the caller **is** a member and simply isn't an admin. 403 leaks nothing they
  don't already know, and 404 would be an outright lie about a household they belong to.

*Blast radius:*
- Mapping lives in one place: `backend/BabyTabs.Api/Http/DomainExceptionResults.cs:11-15`.
- 29 `ForbiddenException` references across 7 backend files.
- Integration tests asserting `Forbidden` — 9 files: `EventServiceTests` (8),
  `BreastEndpointsTests` (6), `HouseholdServiceTests` (4), `SleepEndpointsTests` (3),
  `HouseholdEndpointsTests` (2), `EventEndpointsTests` (2), `BabyEndpointsTests` (2),
  `DiaperEndpointsTests` (1), `BottleEndpointsTests` (1). Re-derive with
  `rg -c "HttpStatusCode.Forbidden|ForbiddenException" backend/BabyTabs.Api.IntegrationTests/*.cs`.
- **The frontend does not branch on 403 anywhere.** It handles 401 (`src/lib/auth.ts:144,154`) and
  404 (`src/lib/households.ts:30`); everything else goes through `parseErrorMessage`. So this is
  invisible to the UI — with the possible exception of `households.ts:30`, which already treats 404
  as "no household yet" and needs checking against the new meaning.
- `docs/architecture.md` and `docs/backend-roadmap.md` state the per-endpoint status codes and would
  go stale.

**In scope (provisional — confirm at discuss):**
- The four membership-based checks return `NotFoundException` instead of `ForbiddenException`.
- Their integration tests flip to asserting 404, keeping a case that proves an unknown id and a
  forbidden id are now indistinguishable.
- Docs updated where they name the codes.

**Out of scope (provisional):**
- The three role-based 403s.
- `ForbiddenException` itself — it stays, still used by the role checks.
- Any change to 401 behaviour or to auth.

**Constraints:**
- Backend conventions: `backend/CLAUDE.md` → `.github/instructions/dotnet-backend.instructions.md`.
- The change must land in the domain/infrastructure layer, not by remapping
  `ForbiddenException → 404` in `DomainExceptionResults` — that would silently convert the
  role-based 403s too.

**Acceptance criteria:** to be written at discuss, once the questions below are answered.

**Open questions:**
1. **Do the three role-based 403s stay 403?** The argument for keeping them is above; the argument
   against is that two different 403 meanings in one service is exactly the kind of split that
   drifts. Decide explicitly rather than by omission.
2. **Should the four duplicated membership checks be collapsed into one shared helper** as part of
   this, or left duplicated and merely changed in place? `EfHouseholdService` repeats the check
   three times with an identical message; `EfEventService` has its own. Collapsing is the obvious
   cleanup but widens the diff across two services.
3. **Does `households.ts:30` still read correctly** once 404 can also mean "not yours"? It currently
   maps 404 to "no household yet" and routes to onboarding — the wrong destination for a caller who
   hit someone else's household.
4. **Is the error message body a leak of its own?** `"You are not a member of this baby's
   household."` returned with a 404 tells the caller the baby exists anyway. The message has to
   change with the code, or the exercise is cosmetic.
