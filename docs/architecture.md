# Architecture & Deploy-Flow — BabyTabs

Design doc for foundation. Reference for `docs/foundation-roadmap.md`. Names/contracts here
are binding for T2–T11.

## 1. Runtime shape — single container

One Docker image, one Cloud Run service. SvelteKit built static (`adapter-static`), emitted
straight into `backend/BabyTabs.Api/wwwroot` (no separate copy step — adapter-static's `pages`/
`assets` options point there directly, see `frontend/vite.config.ts`), served by .NET. Backend
owns `/api/*`; everything else falls to SPA `index.html` (client-side routing). The generated
`wwwroot` contents are gitignored; run `npm run build` in `frontend/` to (re)populate the
folder before running the backend (a fresh clone has no `wwwroot` until then).

```
┌─────────────────────────────────────────┐
│ Container (Cloud Run, port = $PORT/8080) │
│                                           │
│   .NET app                               │
│    ├─ /api/*  → controllers/minimal API  │
│    └─ /*      → static SvelteKit build   │
│                  (SPA fallback index.html)│
└─────────────────────────────────────────┘
```

Rationale: one image, one deploy unit, one URL/origin (no CORS), cheapest Cloud Run
footprint, scales to zero when idle.

## 2. GCP resource graph

```
GitHub repo (push main) ──> GitHub Actions (deploy.yml)
                                │  WIF (keyless, id-token: write)
                                ▼
                    google-github-actions/auth ──> short-lived GCP creds
                                │
              ┌─────────────────┼───────────────────────┐
              ▼                 ▼                       ▼
      Artifact Registry   terraform apply         (uses same creds)
      `babytabs`          (infra/, remote state
        │  (push image      in babytabs-tf-state)
        │   tag=SHA)              │
        │                         ▼
        │                 ┌───────────────────────────────┐
        │                 │ Cloud Run service `babytabs`   │
        └────image:SHA───>│  min_instances=0, port 8080    │
                          │  env ConnectionStrings__Default │
                          │   <- Secret Manager             │
                          └──────────────┬───────────────────┘
                                         │ (network/SSL)
                                         ▼
                          Neon Postgres (external managed service)
                          (secret `babytabs-db-url` holds conn string)
```

Fixed names (must match across all tasks):
- Artifact Registry repo: `babytabs`
- Cloud Run service: `babytabs`
- Secret Manager secret: `babytabs-db-url`
- WIF pool: `github-pool`, provider: `github`
- Terraform state bucket: `babytabs-tf-state`

WIF trust is scoped to `waldemarsson/babytabs` on `main` only — no service-account keys are
ever created or committed; CI/CD authenticate via short-lived OIDC-exchanged tokens.

## 3. Local development

`docker-compose.yml` at repo root brings up:
- `postgres` — local Postgres, matching prod major version.
- `app` — the same single-container image (or a dev-mode equivalent), with
  `ConnectionStrings__Default` pointed at the compose Postgres service.

One command: `docker compose up` → `curl localhost:<port>/api/health` returns `200` (default
ASP.NET Core health-check response), and the backend can reach the compose Postgres.
`.devcontainer/` remains
the editor/codespace entry point and is untouched by this work; it may optionally shell out to
compose for a full-stack dev loop.

## 4. CI → CD flow

**CI (`ci.yml`, on `pull_request`)** — no cloud auth, fast/free:
1. Setup .NET + Node.
2. Backend: `dotnet build` + `dotnet test`.
3. Frontend: `npm ci && npm run build`.
4. Terraform: `fmt -check` + `validate` for `infra/bootstrap/` and `infra/`.

**CD (`deploy.yml`, on `push` to `main`)**:
1. `google-github-actions/auth` via WIF (`id-token: write`, no keys).
2. Build the single Dockerfile image.
3. Push to Artifact Registry `babytabs`, tagged with the commit SHA.
4. `terraform -chdir=infra apply` — updates Cloud Run to the new image, ensures Secret Manager
   wiring is current (Cloud Run reads the Neon URI from `babytabs-db-url`).
5. Run `scripts/smoke.sh <service_url>` against `/api/health` over HTTPS; non-zero exit fails
   the deploy.

```
PR ──> ci.yml (build+test+tf validate, no cloud auth)
main push ──> deploy.yml
   auth (WIF) → build image → push (Artifact Registry, tag=SHA)
   → terraform apply (infra/) → Cloud Run updated
   → smoke check /api/health → pass/fail deploy
```

## 5. Cost note — Neon

Cloud Run scales to zero (`min_instances = 0`) and costs ~$0 when idle. The database now runs
in Neon (outside GCP runtime Terraform) and Cloud Run connects over the network using the
Secret-Manager-provided `ConnectionStrings__Default` URI. Neon has its own free/scale-to-zero
tier, so the runtime stack no longer carries a Cloud SQL standing-cost component.

## 6. Stable contracts (recap)

- Health check: `GET /api/health` → `200` (ASP.NET Core `MapHealthChecks` default response:
  plain-text status, e.g. `Healthy`).
- Routing: `/api/*` → backend; all other paths → SPA `index.html` fallback.
- Container listens on `$PORT` (Cloud Run injects `8080`).
- Backend DB config key: `ConnectionStrings__Default` (Secret Manager in prod, compose env
  locally).
