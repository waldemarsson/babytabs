---
slug: vitamin-d-and-home-tiles
title: Vitamin D daily dose and Today tile restructure
created: 2026-07-31
updated: 2026-08-01
waypoint: discuss
status: approved
document: done
---

# Vitamin D daily dose and Today tile restructure — spec

**Problem / why:** Swedish newborns take 5 drops of vitamin D once a day, and the household has no
way to record it — so the two caregivers can't tell whether it has already been given. Adding it as
yet another card would worsen an existing problem: Feed and Diaper each occupy two slots on Today
(a quick-action button *and* a read-only stat card), so the screen is already longer and noisier
than it needs to be.

**In scope:**
- A once-per-day vitamin D dose (fixed 5 drops), loggable and visible from Today.
- Restructuring Today's quick-action row and stat row into one row of status tiles that are also
  the entry points for their activity.

**Out of scope:**
- Reminders/notifications when the dose is missed (`docs/mvp.md` §1 excludes notifications).
- A configurable dose, a vitamin D history screen, streaks, or any chart.
- Other supplements or medication tracking.
- Anything about what "a day" means. That is the `household-timezone` trail; this one inherits
  whatever definition is in place when it ships (see Constraints).

**Chosen approach:** Vitamin D is modelled as a fourth `EventType`, following the `Weight`
precedent (`backend/BabyTabs.Domain/Events/EventType.cs`): a new enum member with `{"drops":5}` in
the event's `Data` column. No migration is needed — `Events.Type` is a plain `text` column with an
`Enum.Parse` conversion in `AppDbContext` and no CHECK constraint. Unlike `Weight` it joins
`EventTypeSets.TimelineKinds`, so it appears in the Today timeline and inherits the existing
long-press-to-delete flow for free — which is also the only correction path (no toggle-off).

Today's layout becomes: hero card (running session only) → one row of three status tiles
(Sleep / Feed / Diaper, each showing its own last status and acting as its own entry point) →
a full-width vitamin D strip → diaper summary → timeline. This deletes the separate `stat-row`,
whose two cards duplicated the Feed and Diaper buttons.

Layout alternatives considered and rejected: a vertical row list for all four trackables (scales
better to future trackables, but demotes the one-tap sleep toggle); a 2×2 tile grid (biggest
targets, but gives vitamin D the same visual weight as feeding and pushes the timeline below the
fold); adding a vitamin D strip with no restructure (cheapest, but leaves the duplication in place).

**Constraints:**
- `docs/mvp.md` §4.1 — usable one-handed at 03:00. Starting or stopping sleep must stay a single
  tap from Today; the restructure must not turn it into navigate-then-confirm.
- "The current day" is whatever the codebase already means by it, resolved server-side so there is
  one canonical answer. This trail must not introduce its own notion of a day boundary, and must
  reuse the same helper the timeline and diaper counts use — so that when `household-timezone`
  changes that definition, the dose follows automatically with no edit here. The two trails are
  independent and may ship in either order; if this one lands first, the dose resets at 02:00 local
  until the other does.
- All user-visible copy goes through `$lib/i18n` (`t()`), never inline English.
- Frontend conventions in `.github/instructions/references/frontend/*.md` apply, per
  `frontend/CLAUDE.md`.

**Acceptance criteria:**
- [ ] AC1: A new `EventType.VitaminD` exists, is a member of `EventTypeSets.TimelineKinds`, and the
      existing exhaustiveness test in `BabyTabs.Domain.Tests` passes without being weakened.
- [ ] AC2: `POST /api/v1/babies/{babyId}/vitamin-d` creates a vitamin D event with `{"drops":5}`,
      timestamped at server time, scoped to the caller's household membership, and guarded by the
      antiforgery filter like every other mutation.
- [ ] AC3: A second `POST` for a baby that already has a non-deleted dose on the current day returns
      a conflict, so two caregivers tapping at once cannot double-log. The day is resolved through
      the same helper the diaper counts use, not a second implementation.
- [ ] AC4: `GET /babies/{babyId}/today` returns a `vitaminD` summary carrying whether today's dose
      is taken and, when taken, the event id, the timestamp, and who logged it.
- [ ] AC5: Deleting the vitamin D event via the existing `DELETE /events/{eventId}` makes the Today
      summary report it as not taken again, and a fresh `POST` then succeeds.
- [ ] AC6: The vitamin D event appears as a row in the Today timeline with its clock time and a
      description rendered from the active locale.
- [ ] AC7: Today renders one row of three status tiles; the separate stat row is gone, and neither
      Feed nor Diaper appears twice on the screen.
- [ ] AC8: The Sleep tile starts sleep in one tap and stops a running sleep in one tap, preserving
      today's offline rule: disabled when offline unless it would stop a running session.
- [ ] AC9: The Feed tile navigates to the running breastfeed screen when a session is active and to
      the feed picker otherwise; the Diaper tile navigates to the diaper screen.
- [ ] AC10: Each tile shows its own last-known status — Sleep shows time awake (or elapsed while
      sleeping), Feed shows the last feed summary and how long ago, Diaper shows the last diaper
      type and how long ago — with a defined placeholder when nothing has been logged yet.
- [ ] AC11: The vitamin D strip reads as untaken and logs the dose on tap; once taken it reads as
      taken with the clock time and who gave it, and is inert. It is disabled while offline.
- [ ] AC12: `awakeSince` is populated from the last completed sleep's end time instead of being
      permanently `null`, so the Sleep tile's awake state actually renders.

**Edge cases:**
- **Dose logged just before the day rolls over, viewed just after.** The strip resets to untaken and
  the dose leaves today's timeline together, because both read the same day range. They can never
  disagree, whatever that range currently is.
- **Both caregivers tap the strip simultaneously.** One wins, the other gets AC3's conflict; the
  loser's screen refreshes to the taken state rather than surfacing a raw error.
- **Vitamin D row tapped in the timeline.** There is no vitamin D edit screen, so a tap does
  nothing; long-press-to-delete still works, matching AC5.
- **No sleep, feed or diaper logged yet.** Tiles still render, with a placeholder in the status
  slot — the row is the entry point, so it must never be conditional on there being history.
- **Offline.** The vitamin D strip and the start-sleep tile are disabled; Feed and Diaper stay
  tappable because their own screens own the offline messaging.

**Affected areas (current code):**
- `backend/BabyTabs.Domain/Events/EventType.cs` — new `VitaminD` member.
- `backend/BabyTabs.Domain/Events/EventTypeSets.cs` — `VitaminD` joins `TimelineKinds`.
- `backend/BabyTabs.Domain/Events/TodaySummary.cs` — new vitamin D summary on `TodaySummary`.
- `backend/BabyTabs.Domain/Events/IEventService.cs` — the log-dose contract.
- `backend/BabyTabs.Infrastructure/Events/EfEventService.cs` — the write path and the taken-today
  read, reusing whatever day range `TodaysDiapersQuery` (line 675) already uses.
- `backend/BabyTabs.Api/Events/EventEndpoints.cs` — the `vitaminD` event-detail DTO and the Today
  response field.
- New endpoint file alongside `Diapers/DiaperEndpoints.cs` for the write route.
- `frontend/src/routes/+page.svelte` — the layout restructure, the tiles and the strip.
- `frontend/src/lib/components/QuickActionButton.svelte` — absorbed by, or replaced with, a status
  tile component.
- `frontend/src/lib/today-view-model.ts` — `vitaminD`, and `awakeSince` derived from `lastSleep`.
- `frontend/src/lib/types.ts`, `frontend/src/lib/format.ts`, `frontend/src/lib/events.ts` — the new
  event detail kind and its description rendering.
- `frontend/src/lib/i18n/locales/en.ts` — tile, strip and timeline copy.
- New `frontend/src/lib/vitamin-d.ts` client and a vitamin D icon component.

**Open questions:**
- While a sleep session is running, the hero card and the Sleep tile both show elapsed time. Kept as
  an accepted trade-off — the running session earns a banner, and the alternative (dropping the hero
  entirely) costs the "last sleep 1h 20m, ended 16:40" detail line. The plan may revisit it.
