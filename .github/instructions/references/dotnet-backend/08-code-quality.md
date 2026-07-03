## Accessibility / Code Quality

- `InternalsVisibleTo` — use `internal` visibility for implementation details. Grant test projects access via `InternalsVisibleTo` in the `.csproj`, not by making things `public`.
- Constants over magic strings — define route strings, policy names, scheme names, tag names as `const` in a dedicated `Constants/` folder, **one static class per file** (e.g. `Constants/ApiRoutes.cs`, `Constants/RateLimitPolicies.cs`), not one big grab-bag class/file.
- Separate extension method files by concern (`ServiceCollectionExtensions`, `ApplicationBuilderExtensions`, `WebApplicationExtensions`) rather than one giant `Startup`.
- `sealed` on classes that aren't designed for inheritance (e.g. exception handlers, health checks).
