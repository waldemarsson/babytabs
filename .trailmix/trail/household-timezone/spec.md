---
slug: household-timezone
title: Stockholm-only timezone handling
created: 2026-07-31
updated: 2026-07-31
waypoint: discuss
status: approved
document: done
---

# Stockholm-only timezone handling — spec

**Problem / why:** BabyTabs has one household with two users, both in Sweden, but currently mixes
three timezone models:

- user-selectable IANA zones persisted on each account;
- UTC calendar-day boundaries in backend queries and validation;
- device-local formatting, input conversion, and client-side day rebucketing.

The persisted user timezone is not used to resolve backend day boundaries. This makes "Today" and
its summaries disagree around Stockholm midnight and leaves unused profile/API/database complexity.

**In scope:**
- Define `Europe/Stockholm` as the app's single calendar timezone.
- Keep real event timestamps as UTC instants represented by `DateTimeOffset`/ISO 8601.
- Resolve Today/Yesterday, date query boundaries, and "not in the future" validation in Stockholm.
- Derive the current calendar date in Stockholm on the frontend too, wherever it currently derives
  one: the Today/Yesterday fetch keys, the weight `measuredOn` default and `max`, the birth-date
  picker defaults and `max`, and baby-age arithmetic.
- Format wall-clock event times explicitly in Stockholm.
- Remove timezone from user profiles, onboarding, account settings, API contracts, persistence,
  repo documentation, and related tests.
- Replace frontend UTC-day over-fetching and local rebucketing with backend-owned Stockholm dates.
- Cover normal, spring-forward, and fall-back dates in tests, and prove Stockholm display
  independence by running the display assertions under a non-Stockholm test timezone.

**Out of scope:**
- Multiple household or per-user timezones.
- Changing timestamp storage away from UTC.
- Changing `DateOnly` values such as birth dates and weight measurement dates into instants.
- Supporting Swedish wall-time entry while a user's device is configured for another timezone.
- `greeting()`'s morning/afternoon/evening split, which reads the device-local hour. It buckets an
  hour rather than resolving a calendar day, so it is left device-local deliberately.

**Chosen approach:** Hardcode the IANA identifier `Europe/Stockholm` as application policy in one
backend constant and one frontend constant. Do not hardcode `UTC+1` or `UTC+2`; the IANA timezone
database supplies CET/CEST rules and is updated when rules change. Do not depend on the
server/container timezone.

For a requested Stockholm calendar date, the backend constructs local midnight and the following
local midnight, then converts each boundary independently to UTC. It must not convert one boundary
and add 24 hours: Stockholm days can contain 23, 24, or 25 hours around DST transitions.

The frontend needs the mirror-image capability — the Stockholm calendar date for an instant — for
its fetch keys and date inputs. `Intl.DateTimeFormat('sv-SE', { timeZone })` yields `YYYY-MM-DD`
directly, so no dependency is required. Yesterday is derived by calendar arithmetic on that date's
parts, never by subtracting 24 hours from an instant.

Frontend display uses the explicit app timezone. Existing `datetime-local` conversion may continue
to use the device timezone because the supported deployment assumes both devices are configured for
Sweden. Travel-safe local-time parsing would require extra timezone parsing logic or a dependency
and is deliberately excluded.

**Alternatives rejected:**
- Keep per-user zones: flexibility is unused and the backend does not consistently honor them.
- Use browser/server local timezone: behavior would depend on device and deployment configuration.
- Use a fixed UTC offset: it breaks whenever Sweden enters or leaves daylight-saving time.
- Make the zone configurable: unnecessary operational state for a fixed two-user app and another
  opportunity for frontend/backend drift.

**Constraints:**
- Event instants remain UTC in storage and over the wire.
- Calendar dates remain date-only values.
- Day-boundary code has one backend source of truth reused by event lists and summaries.
- The weight date-only storage sentinel is untouched: weights keep anchoring `StartTime` at UTC
  midnight of `measuredOn` and keep reading it back as that same UTC date. Only the event day-range
  helper becomes Stockholm-aware, even though both currently share one `UtcMidnight` helper.
- Frontend current-date derivation must not use `toISOString().slice(0, 10)`, which is the UTC date
  and diverges from Stockholm for the last one or two hours of every UTC day.
- `Europe/Stockholm` must resolve at backend startup; a missing timezone database is a startup error,
  not a UTC fallback.
- Existing behavior for elapsed durations remains instant-based and timezone-independent.
- The frontend test harness currently pins both Vitest projects to `TZ=Europe/Stockholm` (and the
  browser context to `timezoneId: 'Europe/Stockholm'`), so timezone-independence claims are
  unfalsifiable as configured. The harness must expose a non-Stockholm zone to the display
  assertions.

**Acceptance criteria:**
- [ ] AC1: The backend and frontend each define one canonical `Europe/Stockholm` app-timezone
      constant; no feature reads the host timezone to decide a calendar day.
- [ ] AC2: A Stockholm date query includes exactly the instants from local midnight through, but not
      including, the next local midnight on normal, 23-hour, and 25-hour dates.
- [ ] AC3: `/today`, diaper counts, and date-only future validation use the same Stockholm current
      date.
- [ ] AC4: The weight `measuredOn` default and `max`, and the birth-date picker defaults and `max`,
      use the Stockholm current date, so no client-side input constraint rejects a date the backend
      accepts around Stockholm midnight.
- [ ] AC5: Today and Yesterday need no multi-UTC-day frontend fetch or client-side local-day
      rebucketing, and Yesterday is correct on both DST transition dates.
- [ ] AC6: Event clocks render in Stockholm regardless of browser display timezone, demonstrated by
      tests that run under a non-Stockholm timezone and would fail if the code used the host zone.
- [ ] AC7: User profile domain objects, EF mapping, database schema, API payloads, onboarding,
      account settings, integration-test request bodies, and `docs/architecture.md` contain no
      timezone field.
- [ ] AC8: Birth dates and weight measurement dates remain date-only values with no display drift,
      and stored weight `StartTime` values are unchanged by this work.
- [ ] AC9: Existing event ordering, durations, and UTC wire timestamps remain unchanged.

**Evidence:**
- `backend/BabyTabs.Infrastructure/Events/EfEventService.cs:87-92,662-681` uses UTC calendar-day
  boundaries for event lists and diaper counts, with a comment naming it an accepted MVP
  simplification.
- `backend/BabyTabs.Infrastructure/Events/EfEventService.cs:199,433` derive the "today" used by
  weight create/edit future validation from `GetUtcNow().UtcDateTime`.
- `backend/BabyTabs.Infrastructure/Events/EfEventService.cs:209,675,1015` show `UtcMidnight` serving
  the weight date sentinel and the day range from the same helper.
- `frontend/src/lib/today-view-model.ts:85-178` compensates by fetching multiple UTC dates and
  rebucketing them using the device timezone.
- `frontend/src/lib/format.ts:23-29,99-125` formats event clocks and computes baby age using the
  device timezone.
- `frontend/src/routes/growth/weight/+page.svelte:14-18,25,100` and
  `frontend/src/routes/growth/weight/[weightId]/+page.svelte:15,144` derive `measuredOn`'s default
  and `max` from the UTC date, with a comment stating this matches backend validation.
- `frontend/src/routes/onboarding/baby/+page.svelte:13-16`,
  `frontend/src/routes/settings/babies/+page.svelte:16-19`, and
  `frontend/src/lib/components/BabyForm.svelte:37-65` derive birth-date defaults and bounds from the
  device-local date.
- `frontend/vite.config.ts:64,87,94` pin the unit project, the browser context, and the component
  project to `Europe/Stockholm`.
- `backend/BabyTabs.Domain/Auth/User.cs:27-31` persists a user timezone that day handling does not
  consume; `docs/architecture.md:124-125` documents it as part of the `/auth/me` contract.
- `backend/BabyTabs.Api.IntegrationTests/EventEndpointsTests.cs:482`,
  `backend/BabyTabs.Api.IntegrationTests/DiaperEndpointsTests.cs:171`, and
  `backend/BabyTabs.Api.IntegrationTests/UserServiceTests.cs:19-89` send or assert the timezone field.
- Microsoft recommends UTC for portable instants and explicit `TimeZoneInfo` conversion:
  https://learn.microsoft.com/en-us/dotnet/standard/datetime/converting-between-time-zones
- IANA timezone identifiers carry historical and daylight-saving rules:
  https://www.iana.org/time-zones

**Open questions:** None under the Sweden-only device constraint.
</content>
</invoke>
