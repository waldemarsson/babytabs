## Result Pattern (Avoid Exceptions as Flow Control)

Services return a discriminated union / result type instead of throwing for expected errors.

```
Result<TSuccess, ServiceError>
```

Controllers call `.Match(onSuccess, onError)` — no try/catch needed. Expected failures (not found, validation) are data, not exceptions. Exceptions are reserved for truly unexpected conditions.

Define a domain `ErrorCode` enum and map codes to HTTP status codes in one place (`ErrorCode.ToHttpStatusCode()`).

---

## Records for Value Objects

Use `record` types for:
- Error/result types (`ServiceError`)
- DTOs and response wrappers
- Configuration options (where immutability is desired)

Records give structural equality, immutability, and concise syntax. Prefer `record` over `class` for data containers with no behavior.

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

