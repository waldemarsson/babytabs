## Unit Tests

Stack: **xUnit v3 + NSubstitute**

- xUnit v3 (`xunit.v3` package, not `xunit`): test framework. Test projects require `<OutputType>Exe</OutputType>`.
- NSubstitute: mocking (`Substitute.For<IService>()`)

Test naming: `Method_Should_ExpectedResult_When_Condition`

Use `[Theory]` + `[InlineData]` / `TheoryData<T>` for parameterized cases. Encapsulate complex test data in a nested `TheoryData` class inside the test class.

### CancellationToken

Always pass `TestContext.Current.CancellationToken` to any async call that accepts a `CancellationToken` (HTTP client calls, EF Core methods, domain service calls). The `xUnit1051` analyzer (bundled with `xunit.v3`) flags missing tokens as a build error under `TreatWarningsAsErrors`. This also lets a test be cancelled by the runner (timeouts, `Ctrl+C`).

---

## Integration Tests

Stack: **WebApplicationFactory + Testcontainers + xUnit IClassFixture**

### Factory setup
Extend `WebApplicationFactory<TProgram>`. Override `ConfigureWebHost` to:
- Set a dedicated `IntegrationTests` environment (prevents loading cloud-specific services).
- Replace `DbContextOptions` with a Testcontainers real database.
- Swap out JWT validation for a symmetric-key scheme tests control.
- Route named `HttpClient` instances back to the in-process test server (no outbound HTTP).

### Fixture lifetime
Use `IClassFixture<Factory>` + `ICollectionFixture` to share one DB container across all tests in a collection. Implement `IAsyncLifetime` (v3: `InitializeAsync`/`DisposeAsync` return `ValueTask`, and the interface extends `IAsyncDisposable`). Start the container in `InitializeAsync`. If the base factory already implements `DisposeAsync` (e.g. `WebApplicationFactory<T>`), declare it `override`, call `base.DisposeAsync()`, and add `GC.SuppressFinalize(this)`.

`Factory.TimeProvider` is a class-fixture-scoped `FakeTimeProvider`, shared and only ever advanced (`.Advance(...)`) across every test in the class, never reset. Any test that seeds "today" events must anchor the seeded date on `AppTimeZone.ToAppDate(now)`, never the UTC date — late enough in the class's cumulative advance, the UTC and Stockholm calendar days disagree and seeded events silently fall outside the counted day.

### Per-test customization
Use `Factory.WithWebHostBuilder(b => b.ConfigureTestServices(...))` to swap a single service per test class without rebuilding the entire factory.

### Response DTOs
Deserialize responses into the API's real public response records (e.g. `EventResponse`, `BabyResponse`) — never redeclare local duplicate record types per test file. When a DTO contains an enum, pass a shared `JsonSerializerOptions` (e.g. a static `Factory.JsonOptions`) with a `JsonStringEnumConverter(JsonNamingPolicy.CamelCase)` matching the server's `AddHttpJsonOptions` config to `ReadFromJsonAsync<T>()` — the default client-side options don't know about the server's enum converter and will throw `JsonException`.

### Assertions
Test the full HTTP response: status code, response body shape, ProblemDetails fields. Don't test internal state — test what the client sees.

When asserting a `jsonb`-backed column (e.g. `BabyEvent.Data`) is unchanged, compare the deserialized value field-by-field — never as a raw stored JSON string. Postgres' `jsonb` type re-normalises key order (length-then-lexicographic) and whitespace on write, independent of application behavior, so a byte-for-byte string compare tests the driver, not your code.

When asserting a `DateTimeOffset` that has round-tripped through Postgres, compare with a tolerance — `Assert.Equal(expected, actual, TimeSpan.FromMilliseconds(1))`. `timestamptz` stores microseconds while `DateTimeOffset` carries 100ns ticks, so an exact compare fails on truncation alone even when the code under test is correct. Pick a tolerance far smaller than the values you need to tell apart, so it can't mask the bug you're pinning.

---

