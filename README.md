# BabyTabs

PWA for tracking baby sleep, feeding, and diapers. Single-container app: SvelteKit static
frontend served by a .NET backend, deployed to Google Cloud Run.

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
docker compose up
curl localhost:<port>/api/health   # {"status":"ok"}
```

Requires `backend/`, `frontend/`, and `docker-compose.yml` to be in place (see
`docs/foundation-roadmap.md` T5).

## Deploy

Merges to `main` trigger `.github/workflows/deploy.yml`: build the single image, push to
Artifact Registry (`babytabs`), `terraform apply` (`infra/`), deploy to Cloud Run
(`babytabs`), then run `scripts/smoke.sh` against `/api/health`. Auth is keyless via Workload
Identity Federation — no service-account keys are stored.

Full design: [`docs/architecture.md`](./docs/architecture.md).
