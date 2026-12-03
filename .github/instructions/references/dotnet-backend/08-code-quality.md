## Accessibility / Code Quality

- `InternalsVisibleTo` — use `internal` visibility for implementation details. Grant test projects access via `InternalsVisibleTo` in the `.csproj`, not by making things `public`.
- Constants over magic strings — define shared route prefixes, policy names, scheme names, tag names as `const` in a dedicated `Constants/` folder, **one static class per file** (e.g. `Constants/ApiRoutes.cs`, `Constants/RateLimitPolicies.cs`), not one big grab-bag class/file.
  - **Exception: endpoint route templates stay inline** at their `MapGet`/`MapPost`/… call (e.g. `group.MapGet("/babies/{babyId:guid}/sleep/history", …)`). Each template is used once, and reading it beside its handler is what makes the endpoint file self-describing; a constant would only move it out of sight. Only prefixes used by more than one place (e.g. `ApiRoutes.VersionedApiPrefix`, `ApiRoutes.ApiPrefix`) belong in `Constants/`.
- Separate extension method files by concern (`ServiceCollectionExtensions`, `ApplicationBuilderExtensions`, `WebApplicationExtensions`) rather than one giant `Startup`.
- `sealed` on classes that aren't designed for inheritance (e.g. exception handlers, health checks).

---

## Interface / Implementation Naming

Don't name an implementation as "the interface minus the `I`" (`IMagicLinkTokenService` →
`MagicLinkTokenService`) by default. That pattern only communicates "this is *an*
implementation" — it says nothing about *what makes this one distinct*, and it actively hides
the answer to the question a reader asks the moment a second implementation shows up: "which one
is this, and why does it exist?"

Reasons to avoid it:
- **It's a tell that the interface may not be pulling its weight.** If there's exactly one
  implementation and no near-term plan for a second (no test double, no swappable
  provider/strategy), ask whether the interface is earning its abstraction cost at all — vs.
  depending on the concrete type directly. An interface whose only "value" is enabling
  `IFoo`/`Foo` naming is often premature.
- **It gives you nothing to search/grep for.** `EfMagicLinkTokenService` or
  `Sha256MagicLinkTokenService` tells you *how* at a glance; `MagicLinkTokenService` tells you
  nothing beyond "the one that exists".
- **It doesn't scale.** The moment a second implementation appears, the first one usually needs
  an awkward retroactive rename (`MagicLinkTokenService` → `EfMagicLinkTokenService`) that
  touches every call site and DI registration — churn that a distinctive name from day one avoids.

Name the implementation after what makes it specific: the technology/storage it uses
(`PostgresUserRepository`, `RedisSessionStore`), the strategy it implements
(`FixedWindowRateLimiter`), or the external system it wraps (`StripePaymentGateway`). Reserve the
generic `Foo` name for cases where "the default/only one" genuinely *is* the distinguishing fact
(rare — usually only true for adapters with exactly one real backing implementation and a
test-only fake, where the fake gets the distinctive name instead, e.g. `InMemoryUserRepository`).

This does not apply to test doubles — `FakeX`/`StubX`/`InMemoryX` for a test double is the
established, clear convention and should keep the interface name as its base.
