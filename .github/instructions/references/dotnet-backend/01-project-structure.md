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

## Directory.Packages.props (central package management)

Package **versions** live in one file at the backend root; `.csproj` files declare only what they
reference:

```xml
<!-- Directory.Packages.props -->
<ManagePackageVersionsCentrally>true</ManagePackageVersionsCentrally>
<CentralPackageVersionOverrideEnabled>false</CentralPackageVersionOverrideEnabled>
...
<PackageVersion Include="Microsoft.EntityFrameworkCore" Version="10.0.11" />
```

```xml
<!-- any .csproj — no Version attribute -->
<PackageReference Include="Microsoft.EntityFrameworkCore" />
```

- Adding a package means two edits: a `PackageVersion` centrally, a `PackageReference` in the project.
- `CentralPackageVersionOverrideEnabled=false` makes a leftover `Version=` on a `PackageReference` a
  build **error** rather than a silent override of the central value.
- `PackageVersion` entries are grouped in labelled `ItemGroup`s (`Api`, `Infrastructure`, `Testing`),
  alphabetical within each. The labels are documentation only — a package used by two layers still
  gets one entry.

> **Some `PackageVersion` entries are security floor pins, not real dependencies.** A package can be
> listed solely to force a vulnerable *transitive* forward — `Microsoft.OpenApi` and
> `SQLitePCLRaw.bundle_e_sqlite3` are both there for that reason and are referenced by no C# file.
> Searching the codebase for usages will suggest they are dead; deleting them silently reintroduces
> the advisory, because `NU1901`-`NU1904` are in `WarningsNotAsErrors` and will not fail the build.
> Every such pin carries a comment saying so. Before removing any package reference, run:
>
> ```bash
> dotnet list package --vulnerable --include-transitive
> ```
>
> CI runs this too, and fails on a hit — that gate is the backstop, not the first line of defence.

---

