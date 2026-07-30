---
slug: weight-tracking
title: Weight tracking & growth chart
created: 2026-07-30
updated: 2026-07-30
waypoint: discuss
status: approved
document: pending
---

# Weight tracking & growth chart — spec

**Problem / why:** Weight is the one number caregivers are asked for at every check-up, and the app
has nowhere to put it. `docs/mvp.md:20` deferred growth tracking and charts out of the MVP; this
brings the first slice of it back. Weight is not a daily-rhythm event like sleep or feeds, so it
must stay off the Today screen — it needs its own home.

**In scope:**
- New `EventType.Weight` on the existing `events` table, payload `{"grams": 4200}` in the `Data`
  jsonb column. `StartTime` carries the measurement date at UTC midnight; `EndTime` stays null.
- **Containment for new event kinds** (see "The containment" below): make the Today timeline query
  allowlist-based off a single named set, turn `FindIllegalField`'s silent default into a throw, and
  add an enum-exhaustiveness test so a future `EventType` cannot be added without a decision.
- Endpoints: `GET`/`POST /babies/{babyId}/weights`. Edit and delete reuse the existing generic
  `PATCH`/`DELETE /events/{eventId}`.
- New `/growth` screen: hand-rolled SVG line chart over all weights, plus a list of entries below.
- New `/growth/weight` (add) and `/growth/weight/[weightId]` (edit) screens.
- Entry point: a chart icon in the Today header, left of the avatar. No weight data on Today.
- Retroactive entry: the date field defaults to today but accepts any date from the baby's birth
  date to today.
- New `growth` i18n namespace in `frontend/src/lib/i18n/locales/en.ts`.

**Out of scope:**
- Height, head circumference, temperature. Each would be its own `EventType` on the same table; the
  pattern this establishes should make them cheap, but they're a later call.
- WHO/CDC percentile curves or any reference overlay.
- Export, sharing, or printing the chart.
- Multi-baby comparison on one chart. The chart shows the currently selected baby only.
- Units other than grams. No kg/lb toggle.
- Offline capture. Add/edit/delete require a connection, matching every other mutation in the app.

**Chosen approach:** a **4th `EventType.Weight` on the existing `events` table**, which is what
`docs/mvp.md:767` anticipated when it picked a generic jsonb payload so growth would be "easy to add
later". This inherits soft-delete, `loggedBy`, audit timestamps, and the generic
`PATCH`/`DELETE /events/{eventId}` endpoints, and needs **no migration** — `EventType` persists as a
lowercase string via `HasConversion` (`AppDbContext.cs:93`) with no check constraint, so a new enum
member is a code-only change.

Considered and rejected: a separate `weights` table. Cleaner on paper, since a weight has no
start/end time and the `StartTime`/`EndTime` shape is partly dead weight here — but it would mean a
migration, a parallel set of endpoints, and its own soft-delete and audit plumbing, to model four
columns.

**The containment.** Adding a 4th `EventType` breaks three sites in `EfEventService`, and the
existing defaults fail in three different directions:

| Site | Default today | What weight would do |
|---|---|---|
| Timeline `where` (`:87`) | untyped — selects every kind | Appear on the Today screen |
| `MapDetail` (`:832`) | `_ => throw NotSupportedException` | 500 on Today — loud |
| `FindIllegalField` (`:801`) | `_ => null` | **Silently** accept `startTime`/`amountMl`/`pee`/`poop` on a weight edit |

A bare `&& ev.Type != EventType.Weight` fixes only the first and leaves the trap armed for the next
kind. Instead, invert the default so omission is impossible to miss:

1. **Allowlist the timeline query** off a single named set in the domain (`EventType.TimelineKinds`
   or equivalent), rather than excluding weight. A future kind is then invisible on Today by
   default instead of visible-and-crashing, and the two read paths stop disagreeing about how they
   select kinds — `GetTodayAsync` is already allowlist-based (`:34-36`), which is why it needs no
   change and why weight cannot reach it.
2. **`FindIllegalField`'s `_ => null` becomes a throw.** All three existing kinds are already
   covered, so this is behaviour-neutral today and turns the next omission loud instead of quiet.
   Weight gets a real arm: only date and grams are legal.
3. **An enum-exhaustiveness test** over `Enum.GetValues<EventType>()` asserting every member is
   classified — in the timeline set or deliberately out. This is the part that lasts; the other two
   are only as good as whoever remembers them.

This widens the diff into shared read-path code rather than only adding to it. Accepted
deliberately: the `FindIllegalField` default is a latent bug independent of weight, and this is the
moment we're already in that file.

The chart is **hand-rolled inline SVG** in a Svelte component. The frontend has zero runtime
dependencies today (`frontend/package.json` — everything is a devDependency) and a weight-over-time
chart is a polyline plus axis labels. Considered and rejected: LayerChart / Chart.js, which would be
the app's first runtime dep and would need overriding to match the dark design tokens.

**Constraints:** project-wide requirements the plan inherits verbatim.
- Backend conventions: `backend/CLAUDE.md` routes to `.github/instructions/dotnet-backend.instructions.md`.
  Frontend conventions: `frontend/CLAUDE.md` routes to `.github/instructions/frontend.instructions.md`.
- Endpoint shape follows the existing split: creation and listing under `/babies/{babyId:guid}/…`,
  mutation of an existing row under `/{resource}/{id:guid}` (see `backend/BabyTabs.Api/Events/EventEndpoints.cs`
  and `Sleep/SleepEndpoints.cs`).
- Grams are stored as an integer. No floating-point weight anywhere in the stack.
- All user-facing copy goes through `t()`; `en` is the only locale.
- Household scoping and auth match every other baby-scoped endpoint — a caller must be a member of
  the baby's household.
- Soft delete (`DeletedAt`), consistent with `BabyEvent`.

**Acceptance criteria:**
- [ ] AC1: `POST /babies/{babyId}/weights` with `{ measuredOn, grams }` persists an event of type
      `weight` with `{"grams": N}` in `Data` and `StartTime` at UTC midnight on `measuredOn`.
- [ ] AC2: `GET /babies/{babyId}/weights` returns all non-deleted weights for the baby, ordered by
      `StartTime` ascending, then `CreatedAt` ascending.
- [ ] AC3: A weight endpoint called for a baby that doesn't exist returns 404; called for a baby in
      another household, it returns 403 — matching `ResolveAuthorizedBabyAsync` and every other
      baby-scoped endpoint (see "Status codes" below).
- [ ] AC4: `grams` outside 200–30000 is rejected with 422.
- [ ] AC5: `measuredOn` in the future, or before the baby's birth date, is rejected with 422.
- [ ] AC6: `PATCH /events/{id}` updates a weight's date and/or grams; `DELETE /events/{id}` sets
      `DeletedAt` and the row disappears from `GET /babies/{babyId}/weights`.
- [ ] AC7: **Regression — a weight logged today does not appear in `GET /babies/{babyId}/events`
      for that date, and does not cause it to throw.** Without this, weight lands on the home
      screen as a 500.
- [ ] AC8: `GET /today` is unaffected by the presence of weight events — same response with and
      without a weight logged that day.
- [ ] AC9: The timeline query selects by a positive list of kinds, not by excluding weight — adding
      a further `EventType` leaves the timeline unchanged rather than showing the new kind.
- [ ] AC10: `PATCH /events/{id}` on a weight rejects `startTime`, `endTime`, `amountMl`, `pee`, and
      `poop` with 422, naming the offending field.
- [ ] AC11: An exhaustiveness test iterates `Enum.GetValues<EventType>()` and fails if any member is
      neither in the timeline set nor explicitly excluded, with a message that says what to do.
- [ ] AC12: `FindIllegalField` throws rather than returning null for an unclassified `EventType`,
      and every existing kind still returns its current answer (behaviour-neutral for Sleep, Feed,
      Diaper).
- [ ] AC13: The Today header shows a growth icon that navigates to `/growth`.
- [ ] AC14: `/growth` plots every weight as a point on a line chart, x = date, y = grams.
- [ ] AC15: Two weights on the same date both appear in the list, in the order they were added,
      with no time shown anywhere on the screen.
- [ ] AC16: Adding a weight with a past date places it correctly in both the chart and the list.
- [ ] AC17: With zero weights, `/growth` shows an empty state and no chart.
- [ ] AC18: With exactly one weight, the chart shows a single point and no line.
- [ ] AC19: **The y-axis is data-driven, not zero-anchored and not the validation range.** Weights
      of 2900/3100/3400/3800 g fill the chart's height; the axis lands on round values around them
      (e.g. 2800–4000 in 200 g steps), not 0–30000.
- [ ] AC20: A single weight of 3400 g renders on an axis of sensible span around it, not a
      degenerate zero-height range. Two weights 5 g apart don't render as a dramatic climb.
- [ ] AC21: Tapping a list row opens the edit screen; saving updates chart and list.

**Edge cases:**
- **Two weights, same date.** Both plot at the same x. The line connects them in insertion order,
  so it renders as a vertical segment. Accepted as the honest reading of the data.
- **All weights on one date.** The x-axis has zero span; render the points on a single centred tick
  rather than dividing by zero.
- **One weight.** A lone dot, no polyline, and a y-axis that still needs a sensible range around it
  — min == max, so the span must be synthesised (a fixed ±5% or ±200 g window) rather than computed.
- **Two weights a few grams apart.** The computed span is near-zero and the padding dominates.
  Enforce a minimum axis span (~200 g) so a 3400→3405 g pair doesn't render as a dramatic climb.
- **Very long history.** The x-axis labels must thin out rather than overlap.
- **Baby's birth date edited later**, leaving existing weights before it. Existing rows are left
  alone; only new writes are validated against the birth date.
- **Deleting the last weight** returns the screen to the empty state.
- **Two caregivers adding at once.** Insertion order is `CreatedAt`; ties are broken by `Id` so the
  order is stable across refetches.
- **A future `EventType` added by someone who hasn't read this spec.** The exhaustiveness test
  (AC11) fails until they classify it. That's the whole point of it — a brand-new *untyped query*
  written from scratch is still outside what any test can catch, so the named set needs to stay the
  obvious thing to reach for.
- **`PATCH /events/{id}` aimed at a weight with feed/diaper/sleep fields** (`amountMl`, `pee`, …) —
  rejected with 400 per AC10, rather than silently ignored as the current `_ => null` default would.

**Decisions taken (flagged for sign-off):**
- **List order is newest date first**, and within a single date, oldest-added first — the order they
  were added, as asked. The chart runs left-to-right oldest-to-newest, so the list and chart read in
  opposite directions. The alternative is an oldest-first list that matches the chart but buries the
  most recent weight at the bottom.
- **Grams throughout**, including the chart's y-axis labels ("4 200 g"), rather than switching to kg
  for the axis. Consistent, at the cost of wider labels.
- **Status codes follow the codebase, not HTTP folklore.** `DomainExceptionResults.cs:11-15` maps
  `ValidationException → 422` and `ForbiddenException → 403`, and every existing endpoint's tests
  assert that (`DiaperEndpointsTests.cs:101-108`, `BottleEndpointsTests.cs:83-104`). An earlier draft
  of AC3/AC4/AC5/AC10 said 404/400; corrected 2026-07-30 so the review waypoint judges the code
  against what the app actually does. Returning 404 for a baby in another household — hiding its
  existence from non-members — is a defensible idea, but it belongs in `ResolveAuthorizedBabyAsync`
  and applies to every baby-scoped endpoint at once, not to weights alone. Out of scope here —
  tracked as the `not-found-over-forbidden` trail.
- **Validation range 200–30000 g is input validation only** — it rejects a typo like `42` or
  `420000` and has nothing to do with the chart's scale. The two are deliberately unrelated: see
  the y-axis rule below.
- **The y-axis fits the data, and is never anchored at zero.** Baby weight lives in a narrow band
  that moves slowly, so the signal is entirely in the variation within that band — a zero-based
  axis would flatten a 2800→4000 g gain into a barely visible wiggle at the bottom of the frame.
  Domain is `[min, max]` padded outward to round tick values, with a floor on the total span so
  near-identical readings don't render as a dramatic climb. This is the standard call for a trend
  line and the opposite of the rule for bar charts, where zero-anchoring is mandatory.

**Affected areas (current code):**
- `backend/BabyTabs.Domain/Events/EventType.cs` — new `Weight` member, plus the named set of kinds
  the day timeline shows.
- `backend/BabyTabs.Domain/Events/` — new `WeightData.cs` for the `{"grams":N}` payload, alongside
  `DiaperData`/`BottleFeedData`.
- `backend/BabyTabs.Infrastructure/Events/EfEventService.cs` — timeline `where` becomes an allowlist
  (~87); `Weight` arms in the edit path (~290-321), `MapDetail` (~829), and `FindIllegalField`
  (~776-801, whose `_ => null` becomes a throw); plus the weight-list read.
- `backend/BabyTabs.Api/Growth/WeightEndpoints.cs` — new, registered alongside the existing groups.
- `backend/BabyTabs.Domain.Tests/` — new enum-exhaustiveness test.
- `backend/BabyTabs.Api.IntegrationTests/` — AC7/AC8/AC10 coverage.
- **No migration.** `EventType` is a string conversion with no check constraint.
- `frontend/src/routes/+page.svelte` — header gains the growth icon. Nothing else on Today changes.
- `frontend/src/routes/growth/` — new screens.
- `frontend/src/lib/` — new `weights.ts` API client, new `components/WeightChart.svelte`.
- `frontend/src/lib/i18n/locales/en.ts` — new `growth` namespace.

**Open questions:**
- None.
