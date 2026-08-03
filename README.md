# BabyTabs

PWA for tracking baby sleep, feeding, diapers, weight, and a daily vitamin D dose, with charts for
weight and breastfeeding.
Single-container app: SvelteKit static frontend served by a .NET backend, deployed to Google
Cloud Run.

See [`docs/mvp.md`](./docs/mvp.md) for product scope and [`docs/architecture.md`](./docs/architecture.md)
for the runtime/deploy design.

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

`docker-compose.yml` runs Postgres (`babytabs`) plus the backend (`dotnet run` via the .NET SDK
image, source bind-mounted from `backend/`), wired via `ConnectionStrings__Default`. It serves
whatever's already built into `wwwroot` — rebuild the frontend after SPA changes. This is a
dev-only setup; the production single-container image is `docker/Dockerfile` (see T6).

## Deploy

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
| `APP_DOMAIN` | Custom domain for the app (e.g. `baby.example.com`) — used by the post-deploy smoke check |

> **Note:** `workflow_run`-triggered workflows only fire after `deploy.yml` is merged to the
> default branch — the very first merge activates it for all subsequent CI runs.

Full design: [`docs/architecture.md`](./docs/architecture.md).
