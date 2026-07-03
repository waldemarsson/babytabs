## Unit Tests

Stack: **xUnit + NSubstitute**

- xUnit: test framework
- NSubstitute: mocking (`Substitute.For<IService>()`)

Test naming: `Method_Should_ExpectedResult_When_Condition`

Use `[Theory]` + `[InlineData]` / `TheoryData<T>` for parameterized cases. Encapsulate complex test data in a nested `TheoryData` class inside the test class.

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
Use `IClassFixture<Factory>` + `ICollectionFixture` to share one DB container across all tests in a collection. Start the container in `InitializeAsync`, dispose in `DisposeAsync`.

### Per-test customization
Use `Factory.WithWebHostBuilder(b => b.ConfigureTestServices(...))` to swap a single service per test class without rebuilding the entire factory.

### Assertions
Test the full HTTP response: status code, response body shape, ProblemDetails fields. Don't test internal state — test what the client sees.

---

