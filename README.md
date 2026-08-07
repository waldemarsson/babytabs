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
.github/workflows/  CI (ci.yml) + image publishing (deploy.yml)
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

When `ci.yml` completes successfully on `main`, `.github/workflows/deploy.yml` fires
automatically (via `workflow_run`): it checks out the exact validated commit, builds the
single `linux/amd64` image from `docker/Dockerfile`, and publishes it to
`ghcr.io/waldemarsson/babytabs` with the full commit SHA. It updates the `latest` tag only when
that commit is still the current `main` tip. NAS deployment configuration is outside this
repository; it must pull the image and mount persistent local storage at `/data`.

The workflow uses the repository `GITHUB_TOKEN`; no repository variables or external registry
credentials are required. Before anonymous NAS pulls work, an administrator must set the GHCR
package visibility to **Public** in GitHub's package settings.

> **Note:** `workflow_run`-triggered workflows only fire after `deploy.yml` is merged to the
> default branch — the very first merge activates it for all subsequent CI runs.

Full design: [`docs/architecture.md`](./docs/architecture.md).
