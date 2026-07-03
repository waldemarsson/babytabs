## Authentication & Authorization

### Choose a scheme to fit the client

| Scheme | Best for |
|---|---|
| JWT Bearer | Machine-to-machine, SPAs, mobile, public APIs |
| Cookie (secure, HttpOnly, SameSite=Strict) | Server-rendered apps, browser-first flows where you control the client |
| Multiple schemes | APIs serving both browsers and programmatic clients |

The authorization layer is scheme-agnostic. Pick (or combine) schemes at registration time; the rest of the system — policies, handlers, `[Authorize]` — works identically regardless.

> **SPA caveat.** JWT works for SPAs, but storing a bearer token in the browser (localStorage/JS-accessible memory) exposes it to XSS token theft. For browser-first apps prefer the **BFF (Backend-for-Frontend)** pattern: the SPA authenticates against a server-side host that holds the token and issues a secure `HttpOnly` cookie to the browser. Reserve raw JWT-in-browser for cases where a BFF is not viable.

### Multiple authentication schemes
Register more than one scheme when different clients authenticate differently (e.g. cookie for browser sessions, bearer for M2M tokens). Each scheme validates independently. Policies specify which scheme(s) they accept via `AddAuthenticationSchemes(...)`.

For cookie auth, always set:
- `HttpOnly = true` — not readable by JavaScript
- `Secure = true` — HTTPS only
- `SameSite = Strict` (or `Lax` if cross-site redirects are needed) — CSRF mitigation

> **SameSite is not complete CSRF protection.** It is defense-in-depth, not a full defense (older/less-strict browsers, same-site subdomain attacks, `Lax` allowing top-level `GET`-triggered navigations). For cookie-authenticated state-changing endpoints, also use ASP.NET Core **antiforgery tokens** (`AddAntiforgery` + `[ValidateAntiForgeryToken]`, or `[AutoValidateAntiforgeryToken]` globally).

### Policy-based authorization
Never use role strings inline in controllers. Define all policies in one place (service registration) and reference them by constant names.

```csharp
[Authorize(Policy = AuthorizationPolicies.EcomApproved)]
```

Policies can combine multiple requirements (claims, scopes, custom) in a composable way. The policy doesn't care whether the identity came from a cookie or a token.

### Custom `IAuthorizationHandler`
For reusable requirements (e.g. scope check, permission check, audience check), implement `IAuthorizationHandler`. Register as singleton. Keeps policy definitions declarative and scheme-independent.

### Test auth
In integration tests, replace the real auth mechanism with a controllable fake via `PostConfigure<TOptions>`.

- **Bearer:** swap to a symmetric signing key — tests mint their own tokens with any claims.
- **Cookie:** use `WebApplicationFactory`'s test client with `AllowAutoRedirect = false`; set auth cookies directly on requests, or add a test-only `/sign-in` endpoint that issues a cookie based on test claims.

Either way: no real auth server, no external dependency, full control over identity in tests.

---

## CORS

Configure CORS explicitly for browser clients hosted on a different origin.

- Define **named policies** via `AddCors`; never use `AllowAnyOrigin()` together with credentials.
- Whitelist specific origins (ideally from config), and only the headers/methods actually needed.
- Place `UseCors` after `UseRouting` and before `UseAuthentication`/`UseAuthorization`.
- If no browser client consumes the API, omit CORS entirely rather than adding a permissive policy.

---

## Secrets Management

Never commit secrets or read them from `appsettings.json` in source control.

- **Local dev** — `dotnet user-secrets` (per-project, outside the repo).
- **Production** — a secret store (Azure Key Vault, GCP Secret Manager, AWS Secrets Manager) bound into configuration at startup.
- Bind secrets into the same **typed options** classes; validate on startup so a missing secret fails fast.
- Never log secret values; keep them out of exception messages and `ProblemDetails`.

---

