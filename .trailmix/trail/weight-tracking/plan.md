---
slug: weight-tracking
waypoint: plan
status: approved
updated: 2026-07-30
tasks: T1:done T2:done T3:done T4:done T5:done T6:done T7:done
---

# Plan: Weight tracking & growth chart

**Goal:** log a baby's weight against a date and see the history as a line chart on a new `/growth`
screen, without weight ever reaching the Today screen.

**Architecture:** `EventType.Weight` joins the existing three kinds on the `events` table with
`{"grams":N}` in `Data` and `StartTime` at UTC midnight on the measurement date — no migration.
The read paths that would otherwise pick it up are inverted first: the day timeline selects from a
named allowlist in the domain, and `FindIllegalField`'s silent `_ => null` becomes a throw, with a
domain test asserting every `EventType` is classified. New `/babies/{babyId}/weights` endpoints
handle create and list; edit and delete reuse the generic `PATCH`/`DELETE /events/{eventId}`. The
frontend gets a `/growth` route tree with a hand-rolled inline-SVG chart whose scale math lives in a
pure module.

## Global constraints
Copied from `spec.md`. Every task inherits these.
- Backend conventions: `backend/CLAUDE.md` routes to `.github/instructions/dotnet-backend.instructions.md`.
  Frontend conventions: `frontend/CLAUDE.md` routes to `.github/instructions/frontend.instructions.md`.
- Endpoint shape follows the existing split: creation and listing under `/babies/{babyId:guid}/…`,
  mutation of an existing row under `/{resource}/{id:guid}` (see `BabyTabs.Api/Events/EventEndpoints.cs`
  and `Sleep/SleepEndpoints.cs`).
- Grams are stored as an integer. No floating-point weight anywhere in the stack.
- All user-facing copy goes through `t()`; `en` is the only locale.
- Household scoping and auth match every other baby-scoped endpoint — a caller must be a member of
  the baby's household.
- Soft delete (`DeletedAt`), consistent with `BabyEvent`.

**Status codes:** unknown baby → 404, baby in another household → 403, validation failure → 422,
per `BabyTabs.Api/Http/DomainExceptionResults.cs:11-15` and every existing endpoint's tests. An
earlier draft of AC3/AC4/AC5/AC10 said 404/400; `spec.md` was corrected 2026-07-30 and now carries
the reasoning under "Decisions taken".

## File structure

**Backend — domain**
- `backend/BabyTabs.Domain/Events/EventType.cs` — Modify — add the `Weight` member.
- `backend/BabyTabs.Domain/Events/EventTypeSets.cs` — Create — the named classification of every
  `EventType`: what the day timeline shows, and what is deliberately hidden from it.
- `backend/BabyTabs.Domain/Events/WeightData.cs` — Create — the `{"grams":N}` `Data` payload.
- `backend/BabyTabs.Domain/Events/WeightRecord.cs` — Create — read-model projection of one weight
  (no time component anywhere on it).
- `backend/BabyTabs.Domain/Events/EventRecord.cs` — Modify — add `WeightDetailRecord` so `MapDetail`
  can stay total for the `PATCH /events/{id}` response.
- `backend/BabyTabs.Domain/Events/IEventService.cs` — Modify — `LogWeightAsync`, `GetWeightsAsync`,
  and two new optional parameters on `EditEventAsync`.

**Backend — infrastructure**
- `backend/BabyTabs.Infrastructure/Events/EfEventService.cs` — Modify — timeline `where` becomes an
  allowlist off `EventTypeSets.TimelineKinds` (~`:87`); `FindIllegalField`'s `_ => null` becomes a
  throw and gains a `Weight` arm (~`:776-801`); `MapDetail` gains a `Weight` arm (~`:829`); the
  weight write, the weight list read, and the weight branch of the edit path are new.

**Backend — API**
- `backend/BabyTabs.Api/Growth/WeightEndpoints.cs` — Create — `POST`/`GET /babies/{babyId}/weights`
  plus their request/response DTOs.
- `backend/BabyTabs.Api/Events/EventEndpoints.cs` — Modify — `EditEventRequest` gains `MeasuredOn`
  and `Grams`; `ToEventDetailResponse` gains the weight arm; new `WeightDetailResponse` DTO.
- `backend/BabyTabs.Api/Extensions/EndpointRouteBuilderExtensions.cs` — Modify — register the group
  and extend the `MapApi` doc comment.

**Backend — tests**
- `backend/BabyTabs.Domain.Tests/EventTypeSetsTests.cs` — Create — the exhaustiveness test.
- `backend/BabyTabs.Api.IntegrationTests/WeightEndpointsTests.cs` — Create — endpoint-level coverage
  including the Today/timeline regressions.
- `backend/BabyTabs.Api.IntegrationTests/EventServiceTests.cs` — Modify — service-level weight
  read/write/edit coverage alongside the existing event-service tests.

**Frontend**
- `frontend/src/lib/weights.ts` — Create — API client for the weight endpoints.
- `frontend/src/lib/weight-chart.ts` — Create — pure scale/axis math (no Svelte, no DOM).
- `frontend/src/lib/components/WeightChart.svelte` — Create — inline-SVG chart, rendering only.
- `frontend/src/lib/components/icons/GrowthIcon.svelte` — Create — the Today-header chart icon.
- `frontend/src/routes/growth/+page.svelte` — Create — chart + entry list + add button.
- `frontend/src/routes/growth/weight/+page.svelte` — Create — add a weight.
- `frontend/src/routes/growth/weight/[weightId]/+page.svelte` — Create — edit/delete a weight.
- `frontend/src/routes/+page.svelte` — Modify — growth icon in the header, left of the avatar.
- `frontend/src/lib/i18n/locales/en.ts` — Create namespace — `growth`.

**No migration.** `EventType` persists as a lowercase string via `HasConversion`
(`AppDbContext.cs:93`) with no check constraint.

## Public contracts (keep stable across tasks)

**Domain**
- `BabyTabs.Domain.Events.EventType` — gains member `Weight`.
- `BabyTabs.Domain.Events.EventTypeSets` — static class:
  - `IReadOnlyList<EventType> TimelineKinds` — kinds the day timeline shows: sleep, feed, diaper.
    Backed by an array so EF translates `.Contains` to a SQL `IN`; verified by T2's gate, which runs
    against real Postgres.
  - `IReadOnlyList<EventType> HiddenFromTimelineKinds` — kinds deliberately excluded: weight.
  - The two must partition `Enum.GetValues<EventType>()` — that is exactly what T2's test asserts.
- `BabyTabs.Domain.Events.WeightData` — `sealed record WeightData(int Grams)`.
- `BabyTabs.Domain.Events.WeightRecord` — `sealed record WeightRecord(Guid Id, DateOnly MeasuredOn,
  int Grams, string? Notes, string? LoggedByName)`. No `StartTime` on it: the screen must never show
  a time (AC15), so the shape doesn't carry one.
- `BabyTabs.Domain.Events.WeightDetailRecord` — `sealed record WeightDetailRecord(int Grams) :
  EventDetailRecord`.
- `IEventService.LogWeightAsync(Guid userId, Guid babyId, DateOnly measuredOn, int grams,
  string? notes, CancellationToken ct = default) → Task<Result<WeightRecord>>` — persists one weight.
- `IEventService.GetWeightsAsync(Guid userId, Guid babyId, CancellationToken ct = default)
  → Task<Result<IReadOnlyList<WeightRecord>>>` — all non-deleted weights, oldest first.
- `IEventService.EditEventAsync(…, int? amountMl, DateOnly? measuredOn, int? grams,
  CancellationToken ct = default)` — the two new parameters append to the existing signature; `null`
  leaves the field unchanged, as with every other parameter there.

**API wire shapes**
- `POST /api/v1/babies/{babyId}/weights` — body `LogWeightRequest(DateOnly MeasuredOn, int Grams,
  string? Notes)` → `200` with `WeightResponse`.
- `GET /api/v1/babies/{babyId}/weights` → `200` with `WeightResponse[]`.
- `WeightResponse(Guid Id, DateOnly MeasuredOn, int Grams, string? Notes, string? LoggedByName)`
  — `measuredOn` serializes as `"2026-07-30"`.
- `PATCH /api/v1/events/{eventId}` — `EditEventRequest` gains `DateOnly? MeasuredOn` and
  `int? Grams`.
- `WeightDetailResponse(int Grams) : EventDetailResponse` with discriminator `"weight"` — only ever
  reached via the `PATCH` response.

**Frontend**
- `$lib/weights.ts`:
  - `interface Weight { id: string; measuredOn: string; grams: number; notes: string | null;
    loggedByName: string | null }` — `measuredOn` is `YYYY-MM-DD`.
  - `listWeights(babyId: string): Promise<Weight[]>` — oldest first, as returned.
  - `logWeight(babyId: string, measuredOn: string, grams: number): Promise<Weight>`.
  - Edit and delete go through the existing `editEvent(eventId, { measuredOn, grams })` and
    `deleteEvent(eventId)` in `$lib/events.ts`; `EditEventRequest` there gains the two fields.
- `$lib/weight-chart.ts`:
  - `interface ChartPoint { x: number; y: number; grams: number; measuredOn: string }`
  - `interface ChartScale { points: ChartPoint[]; yTicks: { value: number; y: number }[];
    xTicks: { label: string; x: number }[]; yMin: number; yMax: number }`
  - `buildChartScale(weights: Weight[], width: number, height: number): ChartScale` — pure; the
    single place AC19/AC20's axis rules live.

## Tasks

### T1: Domain surface for weight
**Files:** Modify — `BabyTabs.Domain/Events/EventType.cs`, `EventRecord.cs`, `IEventService.cs`;
Create — `EventTypeSets.cs`, `WeightData.cs`, `WeightRecord.cs`
**Deliverable:** the domain compiles with `Weight` as a first-class kind, the timeline
classification named in one place, and the service contract extended. `EfEventService` is updated
only as far as the compiler demands (new interface members, new `EditEventAsync` parameters
threaded through from `EventEndpoints`) — behaviour lands in T2/T3.
**Contract:** everything under "Domain" above, plus the two new `EditEventAsync` parameters.
**Behaviors to cover with tests:** none directly — this task is type surface. T2 tests the set.
**Gate:** `cd backend && dotnet build` — clean, no new warnings (warnings are errors here; XML doc
comments are required on public members).

### T2: Containment — allowlist the timeline, make the default loud
**Files:** Modify — `BabyTabs.Infrastructure/Events/EfEventService.cs`; Create —
`BabyTabs.Domain.Tests/EventTypeSetsTests.cs`
**Deliverable:** `GetEventsForDateAsync` selects by `EventTypeSets.TimelineKinds.Contains(ev.Type)`
rather than by taking every kind; `FindIllegalField`'s `_ => null` becomes
`_ => throw new NotSupportedException(...)` naming the unhandled kind, with a `Weight` arm added so
weight is classified rather than throwing; and the exhaustiveness test fails on any unclassified
`EventType` with a message saying to add the member to `TimelineKinds` or
`HiddenFromTimelineKinds`. Behaviour-neutral for sleep, feed, and diaper.
**Behaviors to cover with tests:**
- Every `EventType` member is in exactly one of the two sets; the failure message names the
  offending member and what to do about it.
- The two sets do not overlap, and neither is empty.
- `PATCH /events/{id}` on each existing kind still rejects and accepts exactly the fields it did
  before — sleep rejects `amountMl`/`pee`/`poop`, feed rejects `startTime`/`endTime`/`pee`/`poop`,
  diaper rejects `startTime`/`endTime`/`amountMl` (existing tests must stay green unchanged).
- A day timeline containing sleep, feed, and diaper events returns all three, in the same order as
  before.
**Gate:** `cd backend && dotnet test` — green, with no existing assertion modified.

### T3: Weight persistence in `EfEventService`
**Files:** Modify — `BabyTabs.Infrastructure/Events/EfEventService.cs`;
`BabyTabs.Api.IntegrationTests/EventServiceTests.cs`
**Deliverable:** `LogWeightAsync` and `GetWeightsAsync` work end to end at the service level;
`EditEventAsync` handles a weight's `measuredOn`/`grams`; `MapDetail` returns
`WeightDetailRecord`; `FindIllegalField`'s `Weight` arm rejects `startTime`, `endTime`, `pee`,
`poop`, and `amountMl`, and the three existing kinds reject `measuredOn` and `grams`.
`LogWeightAsync` stores `StartTime` at UTC midnight on `measuredOn` and leaves `EndTime` null.
**Behaviors to cover with tests:**
- A logged weight persists as `EventType.Weight` with `{"grams":N}` in `Data`, `StartTime` at UTC
  midnight on the given date, `EndTime` null, and `CreatedByUserId` set.
- `GetWeightsAsync` returns non-deleted weights oldest first, breaking same-date ties by
  `CreatedAt` then `Id` so the order is stable across repeated calls.
- `GetWeightsAsync` excludes soft-deleted weights and weights belonging to another baby.
- `grams` at the 200 and 30000 boundaries is accepted; 199 and 30001 are rejected naming `grams`.
- `measuredOn` after today, or before the baby's birth date, is rejected naming `measuredOn`; the
  birth date itself and today are both accepted.
- Editing a weight's `measuredOn` moves its `StartTime` to UTC midnight on the new date; editing
  `grams` rewrites `Data`; both validate on the same rules as the write path.
- Editing a weight with `startTime`, `endTime`, `pee`, `poop`, or `amountMl` is rejected naming the
  offending field; editing a sleep/feed/diaper with `measuredOn` or `grams` is likewise rejected.
- A weight event round-trips through `MapDetail` without throwing.
- Existing weights dated before an edited birth date are left alone — only new writes validate.
- An unknown baby yields not-found; a baby in another household yields forbidden.
**Gate:** `cd backend && dotnet test` — green.

### T4: Weight endpoints
**Files:** Create — `BabyTabs.Api/Growth/WeightEndpoints.cs`,
`BabyTabs.Api.IntegrationTests/WeightEndpointsTests.cs`; Modify —
`BabyTabs.Api/Events/EventEndpoints.cs`, `BabyTabs.Api/Extensions/EndpointRouteBuilderExtensions.cs`
**Deliverable:** `POST`/`GET /api/v1/babies/{babyId}/weights` live behind auth, with the POST
carrying `AntiforgeryEndpointFilter` like every other write; `EditEventRequest` accepts `measuredOn`
and `grams`; `WeightDetailResponse` is registered on the `EventDetailResponse` polymorphic
hierarchy.
**Contract:** the API wire shapes above.
**Behaviors to cover with tests:**
- POST persists and round-trips through GET: same id, `measuredOn`, and `grams`.
- GET returns all of a baby's weights oldest first, and only that baby's.
- POST without an antiforgery token is rejected, matching the other write endpoints.
- Unknown baby → 404; baby in another household → 403, on both POST and GET.
- `grams` outside 200–30000 → 422 naming `grams`; `measuredOn` in the future or before the birth
  date → 422 naming `measuredOn`.
- `PATCH /events/{id}` updates a weight's date and grams and the change is visible in a later GET;
  `DELETE /events/{id}` removes it from GET.
- `PATCH /events/{id}` on a weight with `startTime`, `endTime`, `amountMl`, `pee`, or `poop` → 422
  naming the offending field.
- **Regression:** with a weight logged today, `GET /babies/{babyId}/events?date=<today>` returns
  only the non-weight events for that day and does not throw.
- **Regression:** `GET /babies/{babyId}/today` returns byte-identical content with and without a
  weight logged that day.
**Gate:** `cd backend && dotnet build && dotnet test` — full suite green.

### T5: Frontend weight client and chart math
**Files:** Create — `frontend/src/lib/weights.ts`, `frontend/src/lib/weight-chart.ts`; Modify —
`frontend/src/lib/events.ts`
**Deliverable:** `listWeights`/`logWeight` following the `diapers.ts`/`sleep.ts` shape
(`csrfFetch`, `parseErrorMessage`, throw on non-ok), `EditEventRequest` extended with the two
optional fields, and `buildChartScale` implementing the axis rules as a pure function.
**Contract:** the `$lib/weights.ts` and `$lib/weight-chart.ts` signatures above.
**Behaviors to cover with tests:** no frontend test runner exists in this repo (see Risks) —
`buildChartScale` is instead verified by inspection against these cases, which double as the
manual-check list for T6:
- Weights of 2900/3100/3400/3800 g produce a y-domain that brackets the data on round values
  (~2800–4000 in 200 g steps), never 0-anchored and never the 200–30000 validation range.
- One weight of 3400 g produces a non-degenerate y-domain centred on it, and zero line segments.
- Two weights 5 g apart produce a domain at the ~200 g minimum span, so the line reads as flat.
- All weights on one date produce a single centred x tick, no division by zero.
- Two weights on the same date both produce points, at the same x, ordered as returned.
- A long history thins x-axis labels to a fixed maximum rather than emitting one per point.
- Zero weights produce an empty `points` array that the caller can branch on.
**Gate:** `cd frontend && npm run check && npm run lint` — green.

### T6: `/growth` screen and the Today entry point
**Files:** Create — `frontend/src/lib/components/WeightChart.svelte`,
`frontend/src/lib/components/icons/GrowthIcon.svelte`, `frontend/src/routes/growth/+page.svelte`;
Modify — `frontend/src/routes/+page.svelte`, `frontend/src/lib/i18n/locales/en.ts`
**Deliverable:** a growth icon button in the Today header left of the avatar navigating to
`/growth`; `/growth` renders the chart over all weights plus the entry list below it (newest date
first, oldest-added first within a date, no time rendered anywhere), an empty state when there are
none, and an add button. Auth/onboarding guarding and the loading/error states follow the existing
screens. All copy through the new `growth` namespace.
**Behaviors to cover with tests:** verified by running the app (`/run`) against the T5 case list
plus:
- Today renders unchanged apart from the new icon; no weight data appears on it.
- Zero weights → empty state, no chart drawn.
- One weight → a single dot, no polyline.
- Tapping a list row opens `/growth/weight/{id}`.
**Gate:** `cd frontend && npm run check && npm run lint` — green; app runs and the four states above
render.

### T7: Add and edit weight screens
**Files:** Create — `frontend/src/routes/growth/weight/+page.svelte`,
`frontend/src/routes/growth/weight/[weightId]/+page.svelte`; Modify —
`frontend/src/lib/i18n/locales/en.ts`
**Deliverable:** an add screen with a grams field and a date field defaulting to today and bounded
to `[baby.birthDate, today]`, and an edit screen prefilled from the row with the same fields plus
delete. Both follow the `log/diaper` screen pattern — `LogScreenHeader`, `Button`,
`SavedConfirmation`, `status` state machine, back to `/growth` on success. Server validation
messages surface in the existing error style.
**Behaviors to cover with tests:** verified by running the app:
- Adding with the default date lands today's weight in both chart and list.
- Adding with a past date places it correctly in both.
- The date field will not offer a date before the birth date or after today; a rejected value shows
  the server's message rather than failing silently.
- Editing a row updates chart and list; deleting the last weight returns `/growth` to its empty
  state.
**Gate:** `cd frontend && npm run check && npm run lint` — green; app runs and the flows above work.

## Tests
- AC1 → T3 (persists with UTC-midnight `StartTime` and `{"grams":N}`) / T4 (POST round-trip)
- AC2 → T3 (ordering, stable tie-break) / T4 (GET round-trip)
- AC3 → T4 (unknown baby 404, other household 403 — see the status-code correction)
- AC4 → T3 (boundary values) / T4 (422 naming `grams`)
- AC5 → T3 (future and pre-birth dates) / T4 (422 naming `measuredOn`)
- AC6 → T4 (PATCH updates date and grams; DELETE removes from GET)
- AC7 → T4 (timeline regression: weight absent, no throw)
- AC8 → T4 (Today identical with and without a weight)
- AC9 → T2 (timeline selects from `TimelineKinds`) + T2's partition test
- AC10 → T3 (`Weight` arm of `FindIllegalField`) / T4 (422 naming the field)
- AC11 → T2 (exhaustiveness test with an actionable message)
- AC12 → T2 (`_ => throw`, existing kinds unchanged)
- AC13 → T6 (header icon → `/growth`)
- AC14 → T5 (`buildChartScale` points) / T6 (rendering)
- AC15 → T5 (same-date points) / T6 (list order, no time rendered) — `WeightRecord` carries no time
- AC16 → T7 (past-dated add)
- AC17 → T6 (empty state)
- AC18 → T5 (one point, no segments) / T6 (rendering)
- AC19 → T5 (data-driven round-value y-domain)
- AC20 → T5 (synthesised span for one point; minimum span for near-identical readings)
- AC21 → T6 (row → edit) / T7 (save updates both)

## Risks / trade-offs
- **No frontend test runner.** `frontend/package.json` has no test script and no runner; the gate is
  `npm run check && npm run lint`. AC19/AC20 are pure arithmetic and the natural place for a
  regression, so the math is isolated in `weight-chart.ts` and its cases are written out in T5 for
  inspection and manual verification. Adding vitest is deliberately out of scope — raise it at the
  checkpoint if the automated coverage is wanted instead.
- **`EditEventAsync` reaches ten parameters.** Consistent with the existing style, but it is the
  signature most likely to be the next thing worth refactoring into a changeset record. Not done
  here: it would churn `EventEndpoints` and every existing edit test for no behaviour change.
- **`EventTypeSets.TimelineKinds.Contains` must translate to SQL.** An `IReadOnlyList<EventType>`
  backed by an array translates to `IN`; a set type or a computed collection risks silent
  client-side evaluation over the whole table. T2's gate runs against real Postgres, so a
  translation failure shows up there rather than in production.
- **The exhaustiveness test doesn't cover a brand-new untyped query.** Someone writing a fresh
  `db.Events.Where(...)` without a kind filter is still outside what any test can catch — as the
  spec notes, `TimelineKinds` staying the obvious thing to reach for is the actual mitigation.
- **`DateOnly` on the wire.** `System.Text.Json` serializes it as `"2026-07-30"`, which the
  frontend's `<input type="date">` consumes directly. If a serializer setting interferes, the
  fallback is a `string` DTO field parsed in the endpoint — decided at T4's gate, not before.

## Open questions
- None. The status-code correction above is a flagged decision, not a question.

## Amendments
- 2026-07-30 — T3's "both validate on the same rules as the write path" is narrowed for the edit
  path: `EditEventAsync`'s weight branch validates `measuredOn` against the baby's birth date **only
  when `measuredOn` was actually supplied**. Reason: revalidating the unchanged date against a
  later-edited birth date made pre-existing weights permanently un-editable (even for a grams-only
  typo fix), contradicting `spec.md`'s "existing rows are left alone" edge case. Raised as review
  finding M2; resolution approved by the human at the review checkpoint. The write path is
  unchanged — new weights still validate against the current birth date.
- 2026-07-30 — M3 (T6/T7's "app runs and these states render" gates) is closed by verification in
  production rather than a local click-through, per the human's decision at the review checkpoint.
  AC13, AC14, AC16, AC17, AC18, and AC21 therefore merge verified by code inspection and
  `svelte-check`/`npm run build` only.
