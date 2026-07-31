---
slug: household-timezone
waypoint: review
status: approved
updated: 2026-07-31
findings: M1:fixed L1:fixed L2:fixed L3:fixed
---

# Review: Stockholm-only timezone handling

**Reviewed:** uncommitted working tree on `feat/fixed-timezone` — 35 modified files, 6 untracked
(`git status`, `git diff`, untracked file contents). Against `spec.md` (AC1–AC9) and `plan.md`
(T1–T8 + 4 amendments).

**Caveat on this review's independence:** performed inline by the same context that wrote the
implementation, not by a fresh reviewer agent. Self-review is structurally weaker — it tends to
re-confirm the author's assumptions rather than test them. Findings below were checked by executing
code where possible rather than by reading alone, but an independent pass would be worth more.

**Verdict:** ship-able. 1 MED, 3 LOW, 0 HIGH. Nothing blocks; M1 is a narrow-window behavior change
worth a conscious accept/reject rather than a silent one.

---

## Findings

### M1 · `frontend/src/lib/today-view-model.ts:171` — the diaper count and the timeline it sits above are now selected by two different clocks

`diaperCounts` now comes from `/today`, which the **server** resolves from its own clock
(`TodaysDiapersQuery` → `AppTimeZone.ToAppDate(timeProvider.GetUtcNow())`). The rows underneath come
from `/events?date=…`, where the date is resolved from the **client's** clock
(`timelineDates(new Date())`).

Before this change both were derived from the same fetched rows, so they were incapable of
disagreeing — that was the explicit purpose of the deleted `countDiapers`. The plan's T8 wording,
"the Today timeline's diaper rows and the stat row's count *cannot* disagree, since only one of them
is now computed", is therefore slightly overstated: only one is **computed**, but **two clocks
select** it.

Failure scenario: a device whose clock is materially wrong (or, far more rarely, a refresh landing
within milliseconds of Stockholm midnight) renders "2 today" over three visible diaper rows — the
exact symptom the old client-side recount existed to prevent. `/today` neither accepts a date nor
reports which date it resolved, so the client cannot detect or correct the skew.

Severity is MED, not HIGH, because the window is tiny and the household is two phones with network
time. The principled fix is `/today?date=` (or having `/today` echo its resolved date so the client
can notice disagreement), which is an API change beyond this trail's scope. **Reasonable to accept
and note** — but it should be an explicit decision, since a real invariant was traded away for the
removal of a duplicated implementation.

### L1 · `backend/BabyTabs.Domain/Auth/User.cs:26` — stray blank line left by the property deletion

The record now ends `…Language { get; set; } = "en";` / blank line / `}`. Cosmetic residue of
removing `Timezone`; no analyzer caught it.

### L2 · `frontend/src/lib/format.test.ts` — `formatClockTime` has no midnight case

This whole trail is about the midnight boundary, yet no test pins what `formatClockTime` renders
*at* Stockholm midnight. `hour12: false` combined with a locale has a well-known historical ICU wart
where the hour cycle resolves to `h24` and midnight renders `24:05` instead of `00:05`.

Verified by execution that current ICU renders `00:05` for `en`, `en-US`, `en-GB` and `sv-SE`, so
this is **not** a live bug — but nothing pins it, so an ICU or `getLocaleTag()` change could regress
it silently, and the timeline's small-hours rows are exactly where it would show.

### L3 · `frontend/src/lib/app-timezone.ts:47` — `previousDateString` throws `RangeError` on malformed input

`new Date('nonsense' + 'T00:00:00Z')` yields an Invalid Date, and `toISOString()` then throws
`RangeError: Invalid time value` (verified by execution). The function is exported and validates
nothing.

Not a live defect: today its only callers are `timelineDates` and tests, both feeding it
`appDateString` output. Worth knowing before it is ever pointed at a route param or stored value.

---

## Checked and clean

- **AC1** — one canonical constant per side. `"Europe/Stockholm"` appears in backend code only in
  `AppTimeZone.Id`, and in frontend code only in `APP_TIME_ZONE`; the remaining literals are test
  bodies and comments. Verified by `rg`.
- **AC2** — half-open ranges over 24/23/25-hour days, both 2026 transitions, asserted independently
  rather than by adding 24 hours (`AppTimeZoneTests`, 20 cases).
- **AC3** — `/today`, the diaper tally and weight future-validation all route through
  `AppTimeZone`; the agreement test pins them with a clock between Stockholm and UTC midnight.
- **AC4** — client `max`/defaults and backend validation both resolve the Stockholm today, so the
  client can no longer reject a date the server accepts. `BabyForm` compares `YYYY-MM-DD` strings,
  which sort chronologically and involve no instant — a genuinely zone-free comparison.
- **AC5** — no multi-UTC-day fetch or client rebucketing remains; the Today page dropped from 4 HTTP
  calls to 3 as a side effect.
- **AC6** — falsifiable: the device zone is `Pacific/Auckland` in all three harness slots, and the
  flip turned 13 passing tests red, each a genuine device-zone leak.
- **AC7** — `timezone` is gone from domain, EF mapping, schema, `MeResponse`/`UpdateMeRequest`, UI,
  locale keys and `docs/architecture.md`. Confirmed live: `GET /auth/me` returns keys
  `[email, household, id, language, name]`.
- **AC8** — the weight sentinel is untouched and now carries a `<remarks>` warning against
  "cleaning it up" into `AppTimeZone`; `UtcMidnight` survives, only `UtcDayRange` was removed.
- **AC9** — ordering, durations and wire timestamps unchanged; verified live that `/events` still
  emits `2026-07-01T22:30:00+00:00`.
- **Migration** — a bare `DropColumn` with no data rewrite; applied cleanly to a pre-existing dev
  database carrying real rows, and `DropUserTimezoneMigrationTests` drives the migrator by hand to
  prove a row seeded under the old schema survives.
- **Round-trip budget** — `TodayRoundTripTests`' three-command ceiling still holds;
  `TodaysDiapersQuery` changed its bounds, not its query count.
- **`docs/mvp.md:904`** ("Timezone errors") — inspected, deliberately left: it is a rationale bullet
  for preferring server timestamps, still true, not a stale contract.
- **`weight-chart.ts:165`** (`timeZone: 'UTC'`) — inspected, correctly left: `measuredOn` is a
  date-only value stored against the UTC-midnight sentinel, so UTC is the right frame, consistent
  with `formatBirthDate`.

## Accepted trade-offs now concrete

Not findings — both were signed off in `spec.md`/`plan.md` — but they have moved from hypothetical
to observable and are worth re-confirming with eyes on the result:

- **`datetime-local` stays device-local.** On a device set to another zone, the timeline row reads
  `14:00` (Stockholm) while tapping to edit shows `00:05` (device) in the input. Documented in
  `format.ts` and the spec; irrelevant while both caregivers are in Sweden, visibly wrong abroad.
- **`AppTimeZone.DayRange` assumes local midnight exists.** `TimeZoneInfo.ConvertTimeToUtc` throws
  for a skipped local time. Stockholm transitions at 02:00/03:00 so midnight always exists; a zone
  that springs forward *at* midnight (e.g. some `America/*`) would throw one day a year. Safe as
  written, and only reachable by changing `AppTimeZone.Id` — which the design forbids.

---

## Re-review (2026-07-31)

Delta pass over the four fixes plus regression risk in the code they touched. Untouched items in
"Checked and clean" and "Accepted trade-offs" were not re-litigated.

- **M1 — fixed.** `GET /today` now takes an optional Stockholm `?date=`, threaded through
  `IEventService.GetTodayAsync(… DateOnly? forDate …)` into the renamed `DiapersOnDateQuery`. The
  Today page passes the same `todayDate` it fetches the timeline with, so the count and the rows are
  selected by one clock. Held under two service tests (a server clock deliberately a day ahead of
  the requested date; and the `null` fallback) and three endpoint tests (scoping, malformed date →
  422 with a `date` key, omitted date → 200).
- **L1 — fixed.** Blank line removed; `User.cs` ends at `Language`.
- **L2 — fixed.** Two midnight assertions added, covering `00:05` and `00:00`. Fails if the hour
  cycle ever resolves to `h24`.
- **L3 — fixed, but only after the first attempt was found incomplete.** The initial fix guarded
  format only, so `2026-13-45` and `2026-00-10` matched `^\d{4}-\d{2}-\d{2}$`, parsed to an
  Invalid Date, and still threw the bare `RangeError` the finding was about. Caught by executing the
  guard rather than reading it. Now checks the parsed `Date` as well; both cases are in the theory
  data. In-range-but-nonexistent days (`2026-02-30`) still roll forward silently — accepted and
  documented in the function, since every caller feeds it `appDateString` output.

**Regressions checked, none found**

- Round-trip budget: `TodayRoundTripTests`' three-command ceiling still holds — `DiapersOnDateQuery`
  changed its bounds and name, not the `Concat`/`UNION ALL` shape.
- The three `log/*` routes call `getToday(babyId)` with no date and read only the not-day-scoped
  fields; the `forDate: null` fallback preserves their behaviour, pinned at both service and
  endpoint level.
- Frontend call sites of the widened `getToday` all type-check (`svelte-check`, 0 errors).
- The `previousDateString` guard rejects nothing `appDateString` can emit — `timelineDates` and all
  date-derivation paths still green.

**Gates:** `dotnet test backend/BabyTabs.Domain.Tests` 45 · `dotnet test
backend/BabyTabs.Api.IntegrationTests` 290 · `npm --prefix frontend run test` 225 (14 files) ·
`check` 344 files / 0 errors · `lint`, `format:check`, `build` clean.

**Verdict:** all four findings resolved; no new findings. Ready for `document`.

**One item deferred to `document`:** `docs/architecture.md` documents auth, households and babies
endpoints but has no section for `/today` or `/events` at all, so the new `?date=` parameter has no
existing entry to update. Adding one is a documentation-weight call for that waypoint, not a fix.

---

## Independent review (2026-07-31)

A finding from an outside review, after this trail was already stamped done. Not registered in the
`findings:` frontmatter — the helper only updates ids present at registration time.

- **L4 · `frontend/src/lib/app-timezone.ts:32` — dangling JSDoc. FIXED.** Inserting `appDateParts`
  between `appDateString` and `previousDateString` anchored on the function signature, which dropped
  the new function *between* `previousDateString`'s doc comment and the function it described. The
  result was two stacked JSDoc blocks above `appDateParts` — the first describing a different
  function entirely — and `previousDateString` left undocumented. Reattached, and its doc now also
  records the `RangeError` added for L3.

**Why the inline review missed it:** it read the *diff*, where the insertion looks clean because the
orphaned block is unchanged context. The defect only exists in the assembled file. A reviewer reading
whole files rather than diffs catches this class; a diff reader structurally cannot. Worth
remembering when weighing self-review against an independent pass.

**Gates after the fix:** `npm --prefix frontend run test:unit` 187 · `check` 344 files / 0 errors ·
`lint`, `format:check` clean.
