---
slug: breastfeed-pause
title: Breastfeed pause/resume
created: 2026-07-26
updated: 2026-07-26
waypoint: discuss
status: approved
document: done
---

# Breastfeed pause/resume — spec

**Problem / why:** A breastfeed session is regularly interrupted — burping, a diaper change, the
baby dozing off — but today the only ways to stop the timer are *Switch* (wrong side) or *Finish*
(ends the session and splits one feed into two events). The result is inflated side minutes and a
distorted left/right balance, which is exactly what the next-side recommendation reads from.

**In scope:**
- Pause and resume an active breastfeed session, with paused time excluded from side totals.
- New API endpoints for pause and resume, mirroring the existing start/switch/finish shape.
- Paused state surfaced in the breastfeed session response so a reload or a second device restores
  the session correctly.
- Breastfeed screen: full-width Pause/Resume button above the existing Switch | Finish row, paused
  visual state on the timer card, timer frozen while paused.
- Today screen: a compact live indicator for an in-progress session showing running vs paused, and
  the Feed quick-action routing straight back into the active session.

**Out of scope:**
- Stale-pause handling (auto-finish, warnings, background reaping). A long pause behaves like
  today's long-running session.
- A full active-session card on Today with inline timer and controls — the indicator here is a
  status pill, not a redesign of the Today layout.
- Editing pauses after the fact. Breastfeed events remain non-editable
  (`EfEventService.cs:289`).
- Pause for sleep or bottle logging.

**Chosen approach:** Represent a pause as *the absence of an open segment on an unfinished event* —
no schema change, no new persisted fields.

`BreastFeedData.Segments` already carries `StartedAt`/`EndedAt` per side segment, side totals already
sum only closed segments (`ClosedSegmentMinutes`), and "session is active" is already derived from
`BabyEvent.EndTime is null` — independent of segment state. So:

- **Pause** = close the open segment (`EndedAt = now`), leave `EndTime` null.
- **Resume** = append a new open segment on the same side as the last closed segment.
- Paused time is the gap between segments and is excluded from totals for free.

Alternatives considered: (a) an explicit `PausedAt` field on `BreastFeedData` — redundant, the gap
already encodes it, and it introduces two sources of truth that can disagree; (b) explicit
pause-type segments — changes the segment shape and forces every `Side` consumer to handle a
non-side value.

Consequence to handle: a paused session serialises as `isActive: true, currentSide: null`, which
the frontend currently reads as "finished" — the restore check at
`log/feed/breastfeed/+page.svelte:46-61` requires a non-null `currentSide`. The session response
gains an explicit paused signal so clients never have to infer it from a null.

**Constraints:**
- Follow `.github/instructions/dotnet-backend.instructions.md` and
  `.github/instructions/frontend.instructions.md` and their reference topic files.
- Write endpoints require `AntiforgeryEndpointFilter` and `RequireAuthorization`, matching
  switch/finish.
- All user-facing copy goes through `$lib/i18n` locale files — no literals in components.
- Both Pause and Resume are online-only actions, disabled when `isOnline()` is false, consistent
  with the other session controls.
- Server time is authoritative (`timeProvider.GetUtcNow()`); the client never sends timestamps.

**Acceptance criteria:**
- [ ] AC1: Pausing an active session closes its open segment and leaves the event active — a
      subsequent `GET /today` still reports the session as active.
- [ ] AC2: Time elapsed while paused is excluded from both side totals and the session total.
      Pause at 4 min on left, resume 10 min later, finish 1 min later → left = 5 min.
- [ ] AC3: Resume reopens a segment on the same side that was active at pause.
- [ ] AC4: Pausing an already-paused session, or resuming a running one, returns a 409 conflict
      rather than corrupting the segment list.
- [ ] AC5: Pause/resume on a finished, deleted, non-breast, or unauthorised event returns the same
      status the existing switch/finish endpoints return for those cases.
- [ ] AC6: Reloading the breastfeed screen during a pause restores the paused session — paused
      state, frozen timer, correct side totals — instead of falling back to the side-picker.
- [ ] AC7: Finishing from a paused state succeeds and records totals excluding the trailing pause;
      `EndTime` is the finish time.
- [ ] AC8: The active screen shows Pause while running and Resume while paused, and the current-side
      timer stops advancing while paused.
- [ ] AC9: Today shows a running-vs-paused indicator while a session is in progress, and tapping the
      Feed quick-action during a session goes straight to the breastfeed screen.
- [ ] AC10: A session that was never paused produces byte-identical stored data to today's
      behaviour — existing breastfeed events keep parsing and rendering unchanged.

**Edge cases:**
- Two devices on the same household: the second device's pause on an already-paused session hits
  AC4's 409; the screen surfaces the error and refetches rather than double-closing a segment.
- Pause immediately after start (< 1 min): produces a zero-minute closed segment. Allowed — totals
  round to 0 and the segment list stays well-formed.
- Resume then finish with no elapsed time: the trailing open segment closes at zero minutes; totals
  are unaffected.
- Switch while paused: not offered. The paused screen exposes Resume and Finish only; switching
  sides is done after resuming.
- Offline: both buttons disabled, same as Switch/Finish. No optimistic local pause.
- A session whose stored data fails to deserialise keeps returning the existing
  `ConflictException("Breastfeed session data is invalid.")`.

**Affected areas (current code):**
- `backend/BabyTabs.Infrastructure/Events/EfEventService.cs` — add `PauseBreastAsync` /
  `ResumeBreastAsync` alongside `SwitchBreastAsync` (409–448) and `FinishBreastAsync` (451–479);
  reuse `ResolveActiveBreastEventAsync`. `MapBreastFeedSummary` (584) grows the paused signal.
- `backend/BabyTabs.Domain/Events/IEventService.cs` — the two new service methods.
- `backend/BabyTabs.Domain/Events/TodaySummary.cs` — `BreastFeedSummary` (55–62) gains the paused
  flag.
- `backend/BabyTabs.Api/Feeds/BreastEndpoints.cs` — two new routes + `BreastSessionResponse`
  (120–126) gains the paused field.
- `backend/BabyTabs.Domain/Events/BreastFeedData.cs`, `BreastSegment.cs` — unchanged shape; doc
  comments updated to describe the pause gap.
- `frontend/src/lib/breastfeed.ts` — `pauseBreastfeed` / `resumeBreastfeed` clients,
  `BreastSessionResponse` paused field.
- `frontend/src/routes/log/feed/breastfeed/+page.svelte` — paused step, restore logic (46–61),
  frozen timer (82–100), Pause/Resume button row (263–285).
- `frontend/src/lib/today-view-model.ts` — populate `activeBreastfeed` (currently hardcoded null at
  87) from `today.lastFeed`.
- `frontend/src/routes/+page.svelte` — render the indicator; the Feed action at 155 already branches
  on `activeBreastfeed` and starts working once it's populated.
- `frontend/src/lib/types.ts` — `ActiveBreastfeed` (32–34) gains the fields the indicator needs.
- `frontend/src/lib/i18n/locales/*` — pause/resume/paused copy under `log.breastfeed`.
- Tests: `backend/BabyTabs.Api.IntegrationTests/BreastEndpointsTests.cs`,
  `EventServiceTests.cs`.

**Open questions:**
- None
