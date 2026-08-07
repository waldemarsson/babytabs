# BabyTabs

PWA for tracking baby sleep, feeding, diapers, weight, and a daily vitamin D dose, with charts for
weight and breastfeeding. The SvelteKit static frontend and .NET backend run in one container,
with SQLite persisted on NAS-local storage.

See [`docs/mvp.md`](./docs/mvp.md) for product scope, [`docs/active-roadmap.md`](./docs/active-roadmap.md)
for deferred work, and [`docs/architecture.md`](./docs/architecture.md) for the runtime/deploy design.

## Repo layout

```
backend/    .NET app (SPA host + /api/*)
frontend/   SvelteKit app (adapter-static)
infra/      Terraform (infra/bootstrap = one-time setup, infra/ = runtime)
docker/     Single-container Dockerfile
.github/workflows/  CI (ci.yml) + CD (deploy.yml)
docs/       Product spec, architecture, roadmap
```

## Run locally

```
npm --prefix frontend install
npm --prefix frontend run build   # emits static SPA into backend/BabyTabs.Api/wwwroot
docker compose up
curl localhost:8080/api/health    # 200
```

`docker-compose.yml` runs the backend (`dotnet run` via the .NET SDK image, source bind-mounted
from `backend/`), using SQLite persistence at `/data/babytabs.db` via a named Docker volume. It
serves whatever's already built into `wwwroot` — rebuild the frontend after SPA changes. This is
a dev-only setup; the production single-container image is `docker/Dockerfile` (see T6).

## Deploy

> The existing Cloud Run workflow predates SQLite and does not provide persistent storage for
> `/data/babytabs.db`. Do not use it for the SQLite deployment. NAS deployment configuration is
> intentionally outside this repository change; it must mount persistent local storage at
> `/data`.

When `ci.yml` completes successfully on `main`, `.github/workflows/deploy.yml` fires
automatically (via `workflow_run`): it checks out the exact validated commit, builds the
single image from `docker/Dockerfile`, pushes it to Artifact Registry (`babytabs`) tagged
with the commit SHA and `latest`, then runs `gcloud run deploy` to roll the new image onto
the `babytabs` Cloud Run service. Auth is keyless via Workload Identity Federation — no
service-account keys are stored.

**Required GitHub Actions repo variables** (Settings → Secrets and variables → Actions →
Variables) — must be set before the first deploy runs:

| Variable | Where to get the value |
|---|---|
| `GCP_PROJECT_ID` | Your GCP project id |
| `WIF_PROVIDER` | `infra/bootstrap` Terraform output `workload_identity_provider` |
| `DEPLOY_SA_EMAIL` | `infra/bootstrap` Terraform output `deploy_service_account_email` |
| `APP_DOMAIN` | Custom domain for the app (e.g. `baby.kaktus.nu`) — used by the post-deploy smoke check |

> **Note:** `workflow_run`-triggered workflows only fire after `deploy.yml` is merged to the
> default branch — the very first merge activates it for all subsequent CI runs.

Full design: [`docs/architecture.md`](./docs/architecture.md).
