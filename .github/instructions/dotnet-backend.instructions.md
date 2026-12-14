---
applyTo: "backend/**"
---

# .NET Backend — Mandatory Best Practices

This repo's canonical backend conventions live under `.github/instructions/references/dotnet-backend/`, split by topic. These files are updated independently of your training data — treat them as the source of truth, not your priors.

**Before writing, editing, or reviewing any .NET/ASP.NET Core code under `backend/`, you MUST:**

1. Read the sub-file(s) relevant to your task, using the routing table below. Read directly — no need to open the index first.
2. Apply the documented conventions to any code you write or modify.
3. When a change conflicts with a documented practice, follow the documented practice unless the user explicitly overrides it — call out the conflict rather than silently deviating.
4. When a reference file is outdated or wrong relative to the actual codebase, flag it to the user instead of silently ignoring it.

## Topic routing

Read the file(s) whose topic your change touches. When a change spans several topics, read all that apply. If you genuinely cannot tell which topic covers your change, read all sub-files rather than guessing.

| If your change touches… | Read |
| --- | --- |
| Solution/project layout, `Directory.Build.props`, adding/removing NuGet packages | `references/dotnet-backend/01-project-structure.md` |
| Controllers, `Program.cs`, Problem Details, exception handling, versioning, OpenAPI/Scalar | `references/dotnet-backend/02-api-design.md` |
| HttpClient/Polly, health checks, rate limiting, server limits, observability | `references/dotnet-backend/03-resilience-observability.md` |
| AuthN/AuthZ, CORS, secrets | `references/dotnet-backend/04-security.md` |
| Options pattern, feature flags, configuration | `references/dotnet-backend/05-configuration.md` |
| Result pattern, records/value objects, input validation, `CancellationToken`, calendar days / timezones | `references/dotnet-backend/06-code-patterns.md` |
| Unit or integration tests | `references/dotnet-backend/07-testing.md` |
| Visibility (`internal`/`InternalsVisibleTo`), constants, `sealed`, extension-method layout | `references/dotnet-backend/08-code-quality.md` |

This applies to new files, edits to existing files, and code review/feedback on backend changes. Treat it as a hard requirement, not a suggestion.

The repository may be public: also follow [`AGENTS.md` § Public repository hygiene](../../AGENTS.md#public-repository-hygiene) (no secrets, personal domains or email addresses, real family data or database backups in code, tests or docs).

## Gotchas

- `docker compose -p <name> run -d …` containers survive `docker compose -p <name> down`; remove them with `docker rm -f <id>` first.
- The dev backend serves the PWA from `backend/BabyTabs.Api/wwwroot` only if it existed when the backend started: run `npm run build` in `frontend/` first, or restart the backend container after building (`GET /` answers 500 otherwise).
