## Options Pattern (Configuration)

Use `IOptions<T>` with a validated wrapper (`AddAndValidateOptions`) for all config sections.

- Define a typed options class per section with `SectionKey` constant.
- Place options classes in a dedicated `Options/` folder (e.g. `Options/MagicLinkRateLimitOptions.cs`), namespaced accordingly (`MyApp.Api.Options`) — not loose in the project root. One class per file, mirroring the `Constants/` convention.
- Validate on startup — fail fast if required config is missing rather than NullReferenceExceptions at runtime.
- Never inject `IConfiguration` directly into services. Only inject typed options.

---

## Feature Flags

### Typed options (simple, startup-time)

For flags that gate middleware or service registration at startup, use a typed options class bound to a config section:

```csharp
public class EnabledFeaturesOptions
{
    public const string SectionKey = "EnabledFeatures";
    public bool AddUserIdToLogScope { get; init; }
}
```

Check at startup in `Program.cs` — not at request time:

```csharp
if (configuration.GetSection(EnabledFeaturesOptions.SectionKey)
        .GetValue<bool?>(nameof(EnabledFeaturesOptions.AddUserIdToLogScope)) is true)
{
    app.UseMyMiddleware();
}
```

Register and validate via the same `AddAndValidateOptions` pattern used for all other config sections.

### `IFeatureManager` (runtime, per-request)

For flags that need to be checked at request time (e.g. enable a feature for a subset of users, toggle behaviour without redeploying), use `Microsoft.FeatureManagement`:

```
dotnet add package Microsoft.FeatureManagement.AspNetCore
```

```csharp
// registration
builder.Services.AddFeatureManagement();

// usage in a service or controller
public class MyService(IFeatureManager featureManager)
{
    public async Task DoSomething()
    {
        if (await featureManager.IsEnabledAsync("NewCheckoutFlow"))
        {
            // ...
        }
    }
}
```

Config-driven — flags live in `appsettings.json` under `FeatureManagement`:

```json
{
  "FeatureManagement": {
    "NewCheckoutFlow": true
  }
}
```

Use `[FeatureGate("FlagName")]` on controllers or actions to return 404 automatically when a flag is off. Use `IFeatureManager` directly inside services for finer-grained control.

**When to use which approach:**

| | Typed options | `IFeatureManager` |
|---|---|---|
| Checked at | Startup | Request time |
| Hot-reload support | No (restart needed) | Yes (config reload) |
| Per-user / per-tenant | No | Yes (via filter providers) |
| Best for | Middleware, DI registration | Controllers, services, A/B

---

