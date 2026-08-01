## Result Pattern (Avoid Exceptions as Flow Control)

Services return a discriminated union / result type instead of *throwing* for expected errors.

```
Result<TValue, TError> where TValue : notnull where TError : notnull
```

`Result<TValue>` (single type param) is the common-case alias whose error type is fixed to the
shared `DomainException` hierarchy. Controllers/endpoints call `.Match(onSuccess, onError)` or
`.TryGetValue(out value, out error)` — no try/catch needed. Expected failures (not found,
validation, unauthorized, conflict) are **constructed and returned as data, never thrown**.
Exceptions in the CLR sense (i.e. `throw`) are reserved for truly unexpected conditions.

Define a `DomainException` abstract base with one sealed subtype per failure category
(`ValidationException`, `NotFoundException`, `UnauthorizedException`, `ConflictException`, …) and
map subtypes to HTTP status codes in one place (a `DomainException.ToStatusCode()`-style
extension). This keeps the domain layer ignorant of HTTP while still giving each failure a
distinct, pattern-matchable type (richer than a bare enum, and reuses `Exception`'s
message/inner-exception plumbing without ever unwinding the stack).

---

## Records for Data Types — `init`, Not `set`

Prefer `record` over `class` for any type whose job is to hold data rather than encapsulate
mutable behavior:
- Error/result types (`DomainException` subtypes), DTOs, response wrappers.
- Configuration options (where immutability is desired).
- Domain entities that are constructed once and read thereafter.

**Within a record (or class), default to `init`-only properties.** Reach for a regular `set`
only on a property that is genuinely mutated after construction — and when you do, name it
specifically and document *why* it's mutable, so the exception stands out instead of blending in
with everything else.

```csharp
public sealed record MagicLinkToken
{
    public Guid Id { get; init; } = Guid.NewGuid();
    public required string TokenHash { get; init; }
    public DateTimeOffset ExpiresAt { get; init; }

    // The one field genuinely mutated after creation (marking consumption) — keeps a setter
    // deliberately; everything else on this record is init-only.
    public DateTimeOffset? ConsumedAt { get; set; }
}
```

Records give structural equality, immutability by default, and concise syntax — don't reach for
a plain `class` with settable properties unless the type has real behavior/mutation beyond a
couple of documented exceptions.

---

## Input Validation

Auto-generated `ProblemDetails` covers `[Required]`/model-binding failures, but define an explicit validation strategy for richer rules:

- **DataAnnotations** for simple attribute-based rules on DTOs.
- **FluentValidation** for complex/conditional/cross-field rules, kept out of the DTO.
- **MiniValidation** for minimal-API endpoints.

Validate at the API boundary (DTOs), not in the domain layer, and return validation failures as the standard `ProblemDetails` (`422`/`400`) shape.

---

## CancellationToken Propagation

Controller actions should accept `CancellationToken cancellationToken` and pass it through to all async service calls. When a client disconnects mid-request, the work stops — no wasted DB queries or HTTP calls.

---

## Database Round Trips

Postgres is an external managed service reached over the network, so every command costs tens of milliseconds regardless of how trivial the query is. On read paths the *number* of commands dominates the cost of any one of them. `EfEventService.GetTodayAsync` issues exactly three, and `TodayRoundTripTests` fails if that changes — don't unpick its `Concat` chains back into one-query-per-value for readability.

Two translations make that collapse possible; both are worth reaching for on any new read path:

- **`Concat` of `Take(n)` subqueries** becomes a single `UNION ALL`, so several "latest row per X" reads share one round trip. Split the results by a discriminator column (e.g. `Type`), **never** by position — `UNION ALL` guarantees no row order, and any "newest" semantics must be re-established in memory.
- **A `Select` projection that feeds a `Concat`/`Union` must build its result with object-initializer syntax (`new Row { X = ... }`), never a positional constructor call (`new Row(...)`).** EF Core's query translator can't fold a constructor invocation into a set-operation operand and throws "Unable to translate set operation after client projection has been applied"; a member-init expression translates fine. See `EfEventService.SupportingEventRow`.
- **`EF.Functions.JsonContains(e.Data, """{"key":"value"}""")`** translates to the `@>` operator and works against a `string` property mapped to `jsonb`. Filter a discriminator held inside a JSON column in SQL rather than over-fetching rows and testing them in memory — the latter needs an arbitrary row budget, and anything that falls outside it goes silently missing.

---

## Classifying a New `EventType`

Adding a member to `BabyTabs.Domain.Events.EventType` requires putting it in exactly one of
`EventTypeSets.TimelineKinds` / `EventTypeSets.HiddenFromTimelineKinds` — an exhaustiveness test
over `Enum.GetValues<EventType>()` fails until you do. This exists because the Today timeline
query and `EfEventService.FindIllegalField` both switch on `EventType`, and `FindIllegalField`'s
unhandled case now throws rather than silently returning `null` — an unclassified kind is loud at
test time instead of a silent PATCH-validation hole in production.

---

## Resolving a Calendar Day

Every calendar day in this app is a `Europe/Stockholm` day — never a UTC one, never the host's.
`BabyTabs.Domain.Common.AppTimeZone` is the only place the IANA id appears in backend code:

- `ToAppDate(DateTimeOffset)` — which Stockholm day an instant falls on.
- `DayRange(DateOnly)` — that day's half-open UTC bounds; compare `>= Start && < End`.
- `EnsureAvailable()` — called from `Program.cs` so absent tzdata fails the boot rather than
  silently resolving days some other way on the first request.

Two traps:

- **Never derive the day end by adding 24 hours to the start.** Stockholm days run 23, 24 or 25
  hours, so both bounds are converted independently. `AppTimeZoneTests` pins both 2026 transitions.
- **`EfEventService.UtcMidnight` is not a day boundary.** It is the storage sentinel encoding a
  weight's date-only `measuredOn` into `StartTime`, and it is read back through that same encoding.
  Repointing it at `AppTimeZone` — a plausible-looking cleanup, since the two once shared a helper —
  would silently shift every stored weight date by a day. Day ranges come from
  `AppTimeZone.DayRange`; the sentinel stays UTC.

When a read path resolves "today" server-side *and* the caller also renders rows for that day, let
the caller pass the date instead (see `GetTodayAsync`'s optional `forDate`) — otherwise a
server-resolved figure and a client-resolved list can end up describing different days.

Instants are unaffected: storage, ordering, elapsed durations and wire timestamps all remain UTC
`DateTimeOffset`.

---
