## API Defaults (Program.cs / ServiceCollection)

### Routing
- Enable `LowercaseUrls = true`. REST URIs should be lowercase.
- Add `AddHttpContextAccessor` so `IHttpContextAccessor` is injectable.

### JSON
- Register `JsonStringEnumConverter` globally so enums serialize as strings, not integers.
- Clients should never see magic numbers for enum values.
- For hot paths or AOT/trimmed apps, use `System.Text.Json` **source generators** (`JsonSerializerContext`) to avoid reflection-based (de)serialization.

### Response Compression
- Enable GZip with `EnableForHttps = true`.
- Significant bandwidth saving for JSON-heavy APIs.

> **Security — BREACH attack.** Compressing responses over HTTPS (`EnableForHttps = true`) is unsafe when a response mixes secret material (anti-CSRF tokens, auth tokens, PII) with attacker-influenced/reflected content. Compression ratios can then leak the secret byte-by-byte (BREACH/CRIME class). Do **not** compress such responses — either disable compression for endpoints that echo user input alongside secrets, or ensure secrets are never reflected in compressed bodies.

### API Behavior
- Keep `SuppressMapClientErrors = false` (the default). This lets ASP.NET auto-produce ProblemDetails for model validation errors (400s) without extra code.

### Time
- Register `TimeProvider.System` as a singleton.
- Inject `TimeProvider` instead of calling `DateTime.UtcNow` directly. Makes time controllable in tests.

---

## Problem Details (RFC 9457)

Use `AddProblemDetails` to enable standard error responses across the API.

Customize the `ProblemDetails` shape globally rather than per-handler:
- Set `instance` to `"{METHOD} {path}"` so every error response identifies the offending request.
- Add a correlation id for log cross-referencing. Prefer the distributed-trace id (`Activity.Current?.Id`, the W3C `traceparent`) over `HttpContext.TraceIdentifier`, which is only a per-connection identifier and does not correlate across services. Fall back to `TraceIdentifier` when no `Activity` is present.

```
POST /v1/cart → error → instance: "POST /v1/cart"
```

All error responses (400, 404, 422, 500) should return the same `ProblemDetails` shape. Clients only need one error-handling path.

**Field-scope your `ValidationException`s or the message never reaches the user.** `DomainExceptionResults.ToProblem` only emits an `errors` dictionary when `Failures` is non-empty; otherwise the message goes into `detail`. The frontend's `parseErrorMessage` (`frontend/src/lib/auth.ts`) reads `errors` then `title` — never `detail` — so a plain `new ValidationException("Warning hour must be between 0 and 23.")` surfaces to the caregiver as the status title ("Unprocessable Entity"), not as the sentence you wrote. Use `ValidationException.ForField(nameof(TheField), message)` for anything a user should read.

---

## Global Exception Handler

Implement `IExceptionHandler` (not `IMiddleware`) for unhandled exceptions.

Responsibilities:
1. Log the exception with full context.
2. Set the response status code.
3. Write a `ProblemDetails` body via `IProblemDetailsService`.
4. Return `true` to signal the exception is handled.

Map known exception types (e.g. `NotFoundException → 404`) before falling through to the generic 500 handler. Don't let domain exceptions become 500s just because a service forgot to catch them.

**Middleware order matters.** Register `UseExceptionHandler()` early — before `UseAuthentication()` and `UseAuthorization()` — so exceptions from those middlewares are also caught.

```
UseHttpsRedirection
UseHsts                    ← production only, sets Strict-Transport-Security
UseExceptionHandler        ← catch everything below
UseResponseCompression
UseRouting
UseCors
UseRateLimiter
UseAuthentication
UseAuthorization
```

Notes on order:
- `UseHsts` in production so browsers pin HTTPS (skip in Development to avoid caching localhost).
- `UseResponseCompression` sits early so downstream responses are compressed (subject to the BREACH caveat above).
- `UseCors` must come before `UseAuthentication`/`UseAuthorization` and after `UseRouting`.
- `UseRateLimiter` before auth so abusive traffic is shed cheaply.

---

## Base Controller

Create an abstract `BaseController : ControllerBase` shared by all controllers.

Put here:
- Common `[ProducesResponseType]` declarations (400, 401, 403, 500) so you don't repeat them on every controller.
- `[Produces("application/json")]` — explicit content negotiation.
- Helper methods: `OnSuccess(result)`, `OnError(error)` — centralize status code mapping.

The `OnError` helper must go through `ProblemDetailsFactory` (not manually construct `ProblemDetails`) so the global `CustomizeProblemDetails` pipeline runs and all error responses get consistent fields (traceId, instance, etc.).

---

## API Versioning

Use URL-segment versioning (`/v1/`, `/v2/`).

- `UrlSegmentApiVersionReader` — version is in the URL, not a header or query string. Easy to read, test, and cache.
- Set a `DefaultApiVersion` so unversioned clients get a predictable fallback.
- `ReportApiVersions = true` — response headers tell clients what versions exist.
- Configure `SubstituteApiVersionInUrl = true` for Swagger so docs show real URLs.

Keep old versions alive. Breaking changes go in a new version; never remove an existing one without a deprecation period.

---

## OpenAPI / Scalar

### Use built-in OpenAPI (ASP.NET Core 9+)
`Microsoft.AspNetCore.OpenApi` ships in-box — no third-party generator needed. Add it with `AddOpenApi()` and expose the document with `MapOpenApi()`. Prefer this over Swashbuckle for new projects.

Packages needed:
- `Microsoft.AspNetCore.OpenApi` — document generation (built-in from .NET 9)
- `Scalar.AspNetCore` — modern API explorer UI (replaces Swagger UI)

### Scalar over Swagger UI
Scalar is a modern replacement for Swagger UI. It renders the OpenAPI document with a better developer experience and supports multiple auth flows out of the box. Map it via `MapScalarApiReference()`.

### One document per API version
Generate a separate OpenAPI document per version. Each version maps to its own `MapOpenApi("/openapi/v{version}.json")` endpoint and a corresponding Scalar route.

Avoid hardcoding version names. Derive them by reflecting controller namespaces — any namespace segment matching `V*` is a version:

```csharp
typeof(BaseVersionedController).Assembly.DefinedTypes
    .Where(t => !t.IsAbstract && typeof(ControllerBase).IsAssignableFrom(t))
    .Select(t => t.Namespace?.Split('.').LastOrDefault())
    .Where(s => s is ['V', ..])
    .Distinct(StringComparer.OrdinalIgnoreCase)
    .Select(s => s!.ToLowerInvariant())
    .OrderBy(s => s, StringComparer.Ordinal)
```

New API versions are picked up automatically — no manual registration needed.

### XML comments
Keep `GenerateDocumentationFile=true` in `Directory.Build.props`. Write a `<summary>` on every public controller action. The built-in generator picks these up automatically via `AddDocumentTransformer` or the `IncludeXmlComments` option.

### Security schemes
Register auth schemes in the OpenAPI document via `AddSecuritySchemeTransformer` (built-in) or a custom `IOpenApiDocumentTransformer`. Attach security requirements to operations via `IOpenApiOperationTransformer`, skipping `[AllowAnonymous]` endpoints.

### Polymorphic types
For request/response types using `[JsonPolymorphic]` / `[JsonDerivedType]`, the built-in generator reflects those attributes into `oneOf` schemas automatically — no manual subtype registration required. Verify the discriminator appears correctly in the generated document, especially when targeting code-gen tools (Kiota, NSwag).

### Environment gating
Only expose the OpenAPI endpoint and Scalar UI in non-production environments (or behind auth). The document reveals your full API surface.

---

