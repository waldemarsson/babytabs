## Project Structure

Separate concerns into distinct projects:

- **`MyApp.Domain`** — business models, interfaces, exceptions, enums. No infrastructure deps.
- **`MyApp.Infrastructure`** — EF Core, repositories, external service clients, migrations.
- **`MyApp.Api`** — controllers, DTOs, mappers, middleware config. Depends on Domain + Infrastructure.
- **`MyApp.*.Tests`** — unit tests per project (mirror the project structure).
- **`MyApp.Api.IntegrationTests`** — end-to-end tests against a real HTTP server.

Keep service interfaces in Domain, implementations in Infrastructure. This keeps the domain layer dependency-free and testable.

---

## Directory.Build.props (solution-wide)

Apply these settings once at solution root so every project inherits them:

```xml
<LangVersion>latest</LangVersion>
<Nullable>enable</Nullable>
<ImplicitUsings>enable</ImplicitUsings>
<TreatWarningsAsErrors>true</TreatWarningsAsErrors>
<EnforceCodeStyleInBuild>true</EnforceCodeStyleInBuild>
<GenerateDocumentationFile>true</GenerateDocumentationFile>
<RestorePackagesWithLockFile>true</RestorePackagesWithLockFile>
```

- `TreatWarningsAsErrors` prevents nullable/style debt from accumulating.
- `GenerateDocumentationFile` enables XML doc comments to feed into Swagger/OpenAPI.
- `RestorePackagesWithLockFile` locks dependency versions across restores.

> **Watch the `GenerateDocumentationFile` + `TreatWarningsAsErrors` interaction.** With both on, `CS1591` ("missing XML comment for publicly visible type or member") becomes a build **error**. You must either document every public member or add `CS1591` to `<NoWarn>` (commonly done in Domain/Infrastructure, kept on in the API project to enforce action documentation):
>
> ```xml
> <NoWarn>$(NoWarn);CS1591</NoWarn>
> ```

> **A lock file alone does not guarantee reproducible CI restores.** Without locked mode, restore may still resolve floating/transitive versions and silently rewrite the lock file. Enforce the lock in CI:
>
> ```bash
> dotnet restore --locked-mode
> ```
>
> or set `<RestoreLockedMode>true</RestoreLockedMode>` (guarded to CI, e.g. `Condition="'$(ContinuousIntegrationBuild)' == 'true'"`).

---

