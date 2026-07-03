## Accessibility / Code Quality

- `InternalsVisibleTo` — use `internal` visibility for implementation details. Grant test projects access via `InternalsVisibleTo` in the `.csproj`, not by making things `public`.
- Constants over magic strings — define route strings, policy names, scheme names, tag names as `const` in dedicated `Constants` classes.
- Separate extension method files by concern (`ServiceCollectionExtensions`, `ApplicationBuilderExtensions`, `WebApplicationExtensions`) rather than one giant `Startup`.
- `sealed` on classes that aren't designed for inheritance (e.g. exception handlers, health checks).
