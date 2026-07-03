## HTTP Client Resilience

Use `Microsoft.Extensions.Http.Resilience` (ships with .NET 8+) to add resilience to named `HttpClient` registrations. Never add ad hoc retry loops inside service methods.

**Favor `AddStandardResilienceHandler()` over a custom pipeline.** It applies a well-tuned, batteries-included strategy in the correct order — total-request timeout → retry (exponential backoff + jitter) → circuit breaker → per-attempt timeout — and honours `Retry-After`. Reach for a custom `AddResilienceHandler` only when the standard defaults genuinely don't fit.

```csharp
services.AddHttpClient(HttpClients.MyService, client =>
    {
        client.BaseAddress = options.BaseAddress;
        client.Timeout = options.Timeout;
    })
    .AddStandardResilienceHandler();
```

Tune only what differs from the defaults via the options overload:

```csharp
.AddStandardResilienceHandler(options =>
{
    options.Retry.MaxRetryAttempts = 2;
    options.Retry.ShouldRetryAfterHeader = true;
});
```

> **Only retry idempotent requests.** Blanket retries will re-send `POST`/`PATCH` calls, causing duplicate side effects (double orders, double charges). Restrict retries to safe/idempotent methods via `options.Retry.ShouldHandle`, or require an idempotency key on the downstream API.

If you must hand-roll a pipeline (`AddResilienceHandler`), define the strategy in a shared helper so all clients stay consistent:

```csharp
public static Action<ResiliencePipelineBuilder<HttpResponseMessage>> DefaultRetryStrategy() =>
    builder => builder.AddRetry(new HttpRetryStrategyOptions
    {
        BackoffType = DelayBackoffType.Constant,
        MaxRetryAttempts = 2,
        UseJitter = true,
        Delay = TimeSpan.FromMilliseconds(300),
        ShouldRetryAfterHeader = true
    });
```

A hand-rolled single retry strategy has no circuit breaker or timeout — prefer the standard handler unless you have a specific reason.

### Database resilience (EF Core)

Enable EF Core's built-in execution strategy so transient DB failures retry automatically:

```csharp
services.AddDbContext<AppDbContext>(options =>
    options.UseSqlServer(connectionString, sql =>
        sql.EnableRetryOnFailure(
            maxRetryCount: 5,
            maxRetryDelay: TimeSpan.FromSeconds(30),
            errorNumbersToAdd: null)));
```

- Works for SQL Server, PostgreSQL (`EnableRetryOnFailure` via Npgsql), and others.
- Do **not** use a manual retry loop with EF — the built-in strategy is transaction-aware and won't retry inside an ambient transaction.
- For ambient transactions that span multiple operations, wrap in `IExecutionStrategy.ExecuteAsync` explicitly so the strategy knows where to retry from.

---

## Health Checks

Expose two distinct endpoints:

| Endpoint | Purpose | Checks |
|---|---|---|
| `/health/live` | Kubernetes liveness probe — is the process alive? | Trivial (always healthy unless crashed) |
| `/health/ready` | Kubernetes readiness probe — can it serve traffic? | DB connectivity + migrations applied |

Tag checks and filter by tag in `MapHealthChecks`. This keeps liveness fast and readiness accurate.

> Keep readiness checks cheap and bounded. Running full migration verification on every readiness poll can be expensive under frequent probing; prefer a lightweight "can I open a connection / is schema at expected version" check with a short timeout.

---

## Rate Limiting

Use the built-in rate limiter (`Microsoft.AspNetCore.RateLimiting`, .NET 7+). Register with `AddRateLimiter`, place `UseRateLimiter` early in the pipeline (before auth) so abusive traffic is shed cheaply.

- Choose an algorithm per need: **fixed window** (simple quotas), **sliding window** (smoother), **token bucket** (bursty traffic), **concurrency** (limit in-flight requests).
- Partition by a stable key — API key, authenticated user id, or client IP — via `PartitionedRateLimiter`.
- Return `429 Too Many Requests` with a `Retry-After` header; wire the rejection response through the same `ProblemDetails` shape.
- Apply named policies per endpoint with `[EnableRateLimiting("policy")]` / `[DisableRateLimiting]`.

---

## Transport & Server Limits

- **HSTS** — call `UseHsts()` in production so browsers pin HTTPS (skip in Development to avoid caching localhost). Pair with `UseHttpsRedirection`.
- **Kestrel limits** — set sensible `MaxRequestBodySize`, header size, and `KeepAlive`/request timeouts to bound resource use and mitigate slow-client DoS. Override per-endpoint with `[RequestSizeLimit]` where large uploads are legitimately needed.

---

## Observability

Structured logging alone is not enough for a production-grade API. Adopt **OpenTelemetry** (`OpenTelemetry.Extensions.Hosting` + ASP.NET Core / HttpClient / EF Core instrumentation):

- **Traces** — distributed spans across incoming requests, outbound `HttpClient` calls, and DB queries. The trace id here is the correlation id surfaced in `ProblemDetails`.
- **Metrics** — request rate/latency/error counters via the built-in `Meter` and ASP.NET Core metrics; export to Prometheus/OTLP.
- **Logs** — emit structured logs (message templates, not string interpolation) and enrich a log scope with the trace id / user id.

Export via OTLP to your backend (e.g. Grafana/Tempo, Application Insights, Cloud tracing). Keep the exporter endpoint in typed options.

---

