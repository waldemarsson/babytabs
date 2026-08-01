---
slug: vitamin-d-and-home-tiles
waypoint: plan
status: approved
updated: 2026-07-31
tasks: T1:done T2:done T3:done T4:done T5:done
---

# Plan: Vitamin D daily dose and Today tile restructure

**Goal:** Add one shared, once-per-Stockholm-day vitamin D dose and replace Today's duplicated
quick actions and stats with three actionable status tiles.

**Architecture:** Vitamin D is an `EventType` stored in the existing event table with structured
`{"drops":5}` data, exposed through the existing Today and timeline read models, and written by a
dedicated antiforgery-protected endpoint. `AppTimeZone.ToAppDate` and `AppTimeZone.DayRange` remain
the only calendar-day authority. The Today route keeps data fetching and mutations; a browser-tested
status panel owns the three tiles and vitamin D strip, while `Timeline` retains timeline gestures.

## Global constraints
- `docs/mvp.md` §4.1 — usable one-handed at 03:00. Starting or stopping sleep must stay a single
  tap from Today; the restructure must not turn it into navigate-then-confirm.
- "The current day" is whatever the codebase already means by it, resolved server-side so there is
  one canonical answer. This trail must not introduce its own notion of a day boundary, and must
  reuse the same helper the timeline and diaper counts use — so that when `household-timezone`
  changes that definition, the dose follows automatically with no edit here.
- All user-visible copy goes through `$lib/i18n` (`t()`), never inline English.
- Frontend conventions in `.github/instructions/references/frontend/*.md` apply, per
  `frontend/CLAUDE.md`.
- Backend mutation endpoints require authorization and
  `AddEndpointFilter<AntiforgeryEndpointFilter>()`.
- Preserve `GetTodayAsync`'s three-database-command budget while adding the dose and logger name.

## File structure

### Backend
- `backend/BabyTabs.Domain/Events/EventType.cs` — Modify — add `VitaminD`.
- `backend/BabyTabs.Domain/Events/EventTypeSets.cs` — Modify — classify vitamin D as a timeline
  event.
- `backend/BabyTabs.Domain/Events/VitaminDData.cs` — Create — structured event data and the fixed
  daily dose constant.
- `backend/BabyTabs.Domain/Events/EventRecord.cs` — Modify — add vitamin D timeline detail.
- `backend/BabyTabs.Domain/Events/TodaySummary.cs` — Modify — add the selected Stockholm day's
  vitamin D summary.
- `backend/BabyTabs.Domain/Events/IEventService.cs` — Modify — add the dose write contract.
- `backend/BabyTabs.Infrastructure/Events/EfEventService.cs` — Modify — implement the atomic write,
  date-scoped read, logger projection, detail mapping, and edit-field rejection.
- `backend/BabyTabs.Api/VitaminD/VitaminDEndpoints.cs` — Create — expose the write route.
- `backend/BabyTabs.Api/Extensions/EndpointRouteBuilderExtensions.cs` — Modify — register the route.
- `backend/BabyTabs.Api/Events/EventEndpoints.cs` — Modify — expose vitamin D in Today and event
  response DTOs.
- `backend/BabyTabs.Api.IntegrationTests/EventServiceTests.cs` — Modify — cover service behavior,
  Stockholm boundaries, and service mappings.
- `backend/BabyTabs.Api.IntegrationTests/TodayRoundTripTests.cs` — Modify — preserve Today's
  database-command budget.
- `backend/BabyTabs.Api.IntegrationTests/EventEndpointsTests.cs` — Modify — cover Today and timeline
  wire shapes for an explicitly requested date.
- `backend/BabyTabs.Api.IntegrationTests/VitaminDEndpointsTests.cs` — Create — cover the write route,
  conflict, authorization, antiforgery, concurrency, deletion, and re-log flow.

### Frontend
- `frontend/src/lib/events.ts` — Modify — add vitamin D wire types.
- `frontend/src/lib/types.ts` — Modify — add vitamin D timeline detail.
- `frontend/src/lib/vitamin-d.ts` — Create — post a dose through `csrfFetch`.
- `frontend/src/lib/vitamin-d.test.ts` — Create — cover the client contract and errors.
- `frontend/src/lib/today-view-model.ts` — Modify — carry the dose and derive `awakeSince`.
- `frontend/src/lib/today-view-model.test.ts` — Modify — cover dose and awake-state mapping.
- `frontend/src/lib/format.ts` — Modify — format vitamin D timeline copy.
- `frontend/src/lib/format.test.ts` — Modify — cover localized dose formatting.
- `frontend/src/lib/components/StatusTile.svelte` — Create — render one actionable status tile.
- `frontend/src/lib/components/TodayStatusPanel.svelte` — Create — own the three-tile row and vitamin
  D strip.
- `frontend/src/lib/components/TodayStatusPanel.test.ts` — Create — browser-test the panel's states
  and actions.
- `frontend/src/lib/components/QuickActionButton.svelte` — Delete — superseded by `StatusTile`.
- `frontend/src/lib/components/icons/VitaminDIcon.svelte` — Create — render the timeline and strip
  icon.
- `frontend/src/lib/components/Timeline.svelte` — Modify — render vitamin D and keep its tap inert.
- `frontend/src/lib/components/Timeline.test.ts` — Modify — cover vitamin D rendering, inert tap,
  and unchanged long-press deletion.
- `frontend/src/lib/i18n/locales/en.ts` — Modify — add tile, strip, and timeline copy.
- `frontend/src/routes/+page.svelte` — Modify — wire the panel, dose mutation, refresh/conflict
  behavior, and remove the duplicated stat row.

## Public contracts (keep stable across tasks)
- `EventType.VitaminD` serializes as `"vitaminD"` on the wire and uses the existing enum text
  conversion in storage.
- `VitaminDData(int Drops)` exposes `public const int DailyDrops = 5`; no other production code
  hard-codes the dose.
- `VitaminDDetailRecord(int Drops) : EventDetailRecord`.
- `VitaminDSummary(Guid EventId, DateTimeOffset At, string? LoggedByName)`.
- `TodaySummary` appends `VitaminDSummary? VitaminD`; `null` means no non-deleted dose exists for the
  requested Stockholm date.
- `IEventService.LogVitaminDAsync(Guid userId, Guid babyId, CancellationToken ct = default)` returns
  `Task<Result<EventRecord>>`; it always timestamps the dose from `TimeProvider`.
- `POST /api/v1/babies/{babyId}/vitamin-d` accepts no body and returns `200 EventResponse`, `409`
  when that baby already has a non-deleted dose on the current Stockholm date, and the route's
  normal `401`/`403`/`404` responses.
- `VitaminDDetailResponse(int Drops) : EventDetailResponse` uses discriminator `"vitaminD"`.
- `VitaminDSummaryResponse(Guid EventId, DateTimeOffset At, string? LoggedByName)`.
- `TodayResponse` appends `VitaminDSummaryResponse? VitaminD`.
- `$lib/events` exports
  `VitaminDSummary { eventId: string; at: string; loggedByName: string | null }`;
  `TodayResponse.vitaminD` is `VitaminDSummary | null`; event response unions gain `vitaminD`.
- `$lib/vitamin-d` exports `logVitaminD(babyId: string): Promise<EventResponse>` and a local
  `VitaminDAlreadyLoggedError`; only a 409 produces that typed error, while other failures retain
  the server's parsed message.
- `$lib/types.EventDetail` gains `{ kind: 'vitaminD'; drops: number }`.
- `TodayViewModel` gains `vitaminD: VitaminDSummary | null`; `awakeSince` is the last completed
  sleep's end time, falling back to its start time.
- `StatusTile` accepts `{ label; value; meta?; icon; onclick?; primary?; disabled?; pending? }`.
- `TodayStatusPanel` receives the three preformatted tile status values, action callbacks, sleep
  action state, `vitaminD`, vitamin D pending/error state, and online state. It always renders all
  three tiles and owns the strip's taken/untaken semantics.

## Tasks

### T1: Domain contracts
**Files:** Modify — `EventType.cs`, `EventTypeSets.cs`, `EventRecord.cs`, `TodaySummary.cs`,
`IEventService.cs`; Create — `VitaminDData.cs`.
**Deliverable:** The domain can represent, classify, summarize, and request a fixed vitamin D dose.
**Contract:** The domain contracts listed above.
**Behaviors to cover with tests:** The existing event-type classification test passes unweakened;
vitamin D is a timeline kind and is not added to unrelated sets.
**Gate:** `dotnet test backend/BabyTabs.slnx` is green.

### T2: Atomic write and date-scoped read
**Files:** Modify — `EfEventService.cs`, `EventServiceTests.cs`, `TodayRoundTripTests.cs`.
**Deliverable:** Logging authorizes the caller, takes a transaction-scoped lock on the baby row,
checks the half-open `AppTimeZone.DayRange(AppTimeZone.ToAppDate(now))`, and either stores one
instant vitamin D event or returns a conflict. `GetTodayAsync(forDate)` includes that date's latest
dose and logger name without adding a fourth database command.
**Contract:** `LogVitaminDAsync` and `TodaySummary.VitaminD`.
**Behaviors to cover with tests:** First dose succeeds with five drops and server time; another
baby's dose does not conflict; a same-day non-deleted dose conflicts; a soft-deleted dose does not;
Stockholm midnight and DST boundaries use `AppTimeZone`; an explicit Today date overrides the
server clock; delete removes the summary and allows re-log; logger name is present; malformed data
uses the established fallback; unauthorized access preserves 404-before-403 behavior; Today still
issues exactly three database commands.
**Gate:** `dotnet test backend/BabyTabs.slnx` is green.

### T3: HTTP surface
**Files:** Create — `VitaminDEndpoints.cs`, `VitaminDEndpointsTests.cs`; Modify —
`EndpointRouteBuilderExtensions.cs`, `EventEndpoints.cs`, `EventEndpointsTests.cs`.
**Deliverable:** The write route, Today response, and timeline response expose the contracts above;
all exhaustive backend mappings include vitamin D.
**Contract:** The HTTP contracts listed above.
**Behaviors to cover with tests:** POST persists and returns drops = 5; missing antiforgery and
authentication are rejected; household authorization is enforced; two concurrent POSTs produce
exactly one success and one 409 with one stored non-deleted dose; a second sequential POST returns 409;
the requested-date Today response and matching timeline both include the dose; delete makes Today
return `vitaminD: null` and permits a new POST.
**Gate:** `dotnet test backend/BabyTabs.slnx` is green.

### T4: Frontend data and view model
**Files:** Create — `vitamin-d.ts`, `vitamin-d.test.ts`; Modify — `events.ts`, `types.ts`,
`today-view-model.ts`, `today-view-model.test.ts`, `format.ts`, `format.test.ts`, `en.ts`.
**Deliverable:** Frontend wire types match T3, the client posts with no invented body, Today carries
the dose, timeline descriptions use the locale, and awake state comes from the last completed
sleep.
**Contract:** The frontend data contracts listed above.
**Behaviors to cover with tests:** The client uses the correct URL, method, CSRF helper, parsed
server errors, and typed 409 error; the view model passes through present/null dose states;
`awakeSince` uses a completed sleep's end, falls back to its start, and is null for active/no sleep;
vitamin D maps to timeline detail and formats through the active locale.
**Gate:** `npm run test -- --project unit` and `npm run check` are green from `frontend/`.

### T5: Today status panel and timeline
**Files:** Create — `StatusTile.svelte`, `TodayStatusPanel.svelte`,
`TodayStatusPanel.test.ts`, `VitaminDIcon.svelte`; Delete — `QuickActionButton.svelte`; Modify —
`Timeline.svelte`, `Timeline.test.ts`, `+page.svelte`.
**Deliverable:** Today renders header, running-sleep hero when applicable, one row of Sleep/Feed/
Diaper status tiles, the vitamin D strip, diaper summary, and timeline. The old quick-action and
stat rows are gone. Route callbacks preserve sleep, feed, diaper, refresh, offline, and error
behavior.
**Contract:** The component contracts listed above.
**Behaviors to cover with tests:** All three tiles render with placeholders and with populated
states; sleep invokes one callback and honors pending/offline/running rules; feed and diaper remain
tappable; an active breastfeed appears in the Feed tile; untaken vitamin D is actionable only
online; taken vitamin D shows time/logger and is inert; pending and error states are accessible; the
route catches `VitaminDAlreadyLoggedError` and refreshes to taken instead of showing a raw error;
vitamin D timeline rows show the icon/time/localized description, ignore taps, and retain
long-press deletion.
**Gate:** `npm run lint`, `npm run format:check`, `npm run check`, `npm run test`, and
`npm run build` are green from `frontend/`.

## Tests
- AC1 → T1 / enum classification and unchanged exhaustiveness test.
- AC2 → T2–T3 / persisted five-drop event, server time, household scope, and antiforgery.
- AC3 → T2–T3 / Stockholm range plus serialized concurrent writes returning one 409.
- AC4 → T2–T3 / requested-date Today summary with event id, time, and logger.
- AC5 → T2–T3 / delete clears Today and permits re-log.
- AC6 → T3–T5 / timeline wire detail and localized, deletable UI row.
- AC7 → T5 / browser-tested three-tile panel with no duplicated stat row.
- AC8 → T5 / one-tap sleep callback and offline/running rules.
- AC9 → T5 / Feed and Diaper callbacks preserve route destinations.
- AC10 → T4–T5 / populated and placeholder status values.
- AC11 → T4–T5 / online untaken action, taken metadata, inert state, and 409 refresh.
- AC12 → T4 / completed-sleep awake derivation.

## Risks / trade-offs
- The transaction-scoped baby-row lock is PostgreSQL-specific, but the infrastructure already
  targets Npgsql. It avoids a timezone expression in a unique index and serializes only concurrent
  vitamin D writes for the same baby; the Stockholm day remains defined solely by `AppTimeZone`.
- Adding the logger name to Today requires widening the existing union projection. The
  three-command regression test prevents an accidental extra lookup.
- The route itself has no browser harness. `TodayStatusPanel` owns the visible states and click
  semantics so AC7–AC11 are component-tested; route code is limited to existing navigation and
  mutation callbacks.
- The running-sleep hero and Sleep tile both show elapsed time. This duplication was accepted at
  the spec checkpoint.
- `TodaySummary` and `TodayResponse` are positional records; appending the nullable field minimizes
  churn, and compiler plus integration tests cover construction and serialization sites.

## Open questions
- None

## Amendments
- 2026-07-31 — `EventServiceTests.GetTodayAsync_Should_ComputeDiaperCounts_PerSection16_4Rules`
  (an existing test, outside this trail's behavior scope) anchored its seeded events on the *UTC*
  date while `GetTodayAsync` resolves the *Stockholm* date. Once earlier tests in the class advance
  the shared `FakeTimeProvider` past 22:00 UTC the two dates disagree and every seeded event falls
  outside the counted day, so the test failed with `DiaperCounts(0,0,0,0)`. Anchor changed to
  `AppTimeZone.ToAppDate(now)`. Pre-existing latent defect surfaced by this trail's run timing, not
  caused by the vitamin D changes; applied unilaterally to unblock the T1–T3 gate, pending human
  review at the review checkpoint.
- 2026-07-31 — same latent defect, two more instances, surfaced during T5's final full-suite
  verification (real wall-clock time landed within ~30 min of Stockholm midnight, so the shared
  `FakeTimeProvider`'s cumulative `.Advance()` calls pushed past the UTC/Stockholm day boundary
  partway through the run): `EventServiceTests.EditEventAsync_Should_UpdateDiaperFields_AndRecomputeTodayCounts`
  anchored a diaper's `changedAt` on the UTC date, and `LogWeightAsync_Should_RejectMeasuredOnInTheFuture_NamingMeasuredOn`
  anchored "tomorrow" on the UTC date — both now anchor on `AppTimeZone.ToAppDate(now)` instead,
  same fix shape as the entry above. Both pass in isolation, confirming this is the shared-clock
  fixture's pre-existing fragility, not a regression from this trail's changes; not part of this
  trail's own behavior scope.
- 2026-08-01 — fixing review finding L2 added one export beyond the plan's stated `$lib/vitamin-d`
  contract: `logVitaminDWithRecovery(post, refresh): Promise<string>` (returns `''` on success, the
  failure message otherwise). The route has no browser harness, so the post→409→refresh
  orchestration was extracted into this pure function to make the conflict-then-failed-refresh path
  unit-testable; `handleVitaminDAction` is now a thin wrapper over it and no longer imports
  `VitaminDAlreadyLoggedError` directly. `logVitaminD` and `VitaminDAlreadyLoggedError` are
  unchanged. Human selected L2 at the review checkpoint; the extraction shape was the implementer's
  call.
