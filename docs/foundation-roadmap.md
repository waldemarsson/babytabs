# Foundation MVP Roadmap — BabyTabs PWA

Ordered, self-contained tasks (**T1–T11**) that stand up an empty-but-deployable monorepo
before any app feature is built. Each task is scoped to start its own planning/build session:
say **"start planning on T3"** (or any `Tn`) and that task's row below is the brief.

- **Full detail:** the approved `spec.md` + `plan.md` for this foundation live in the workflow
  feature `foundation-scaffolding`; this roadmap is the committed, referenceable index.
- **Source of truth for scope/stack:** [`docs/mvp.md`](./mvp.md) §18–19.
- **Deliverable of the foundation:** empty repo that builds one Docker image (SvelteKit static
  SPA served by .NET, API at `/api/*`) and deploys to Google Cloud Run via GitHub Actions +
  Workload Identity Federation, with infra in Terraform. App features come after.

## Fixed decisions (apply to every task)
- Stack (`mvp.md` §18): **.NET** backend, **SvelteKit** frontend, **PostgreSQL**, **Cloud Run**
  hosting, **Neon** DB, **PWA** client.
- **Monorepo**, single **prod** environment (no staging).
- **Single Cloud Run service** — SvelteKit built static (`adapter-static`), served by .NET; API
  under `/api/*`; same origin; scales to zero.
- **Terraform** for infra; **GitHub Actions** for CI/CD; **Workload Identity Federation**
  (keyless — no service-account keys committed).
- Cost-minimizing; preserve existing `docs/` and `.devcontainer/`.

## Stable contracts (shared across tasks — keep these names)
- Health: versioned + split — `GET /api/v1/health/live` (liveness) and `GET /api/v1/health/ready`
  (readiness, DB reachable) → `200` (ASP.NET Core default health-check response, plain-text status
  body; smoke check uses `/ready`).
- Routing: all API routes are versioned under `/api/v1/*`; the SPA fallback guards on the `/api`
  prefix, so unmatched `/api/*` 404s and everything else falls through to SPA `index.html`.
- Container: listens on env `PORT` (Cloud Run `8080`); one port serves SPA + API.
- DB: backend reads `ConnectionStrings__Default` (Secret Manager in prod, compose locally).
- GCP/Terraform names: Artifact Registry `babytabs`, Cloud Run `babytabs`, secret
  `babytabs-db-url`, WIF pool `github-pool` + provider `github`, state bucket
  `babytabs-tf-state`.
- Primary URL: `https://baby.example.com` (custom domain via Cloud Run domain mapping,
  Preview feature; default `*.run.app` URL still exists). Smoke check targets the custom
  domain via `APP_DOMAIN` repo variable.
- Triggers: `ci.yml` on `pull_request` and `push` to `main`; `deploy.yml` on `workflow_run` (CI succeeds on `main`).

## Status

| Task | Status |
|------|--------|
| T1 — Architecture & deploy-flow design doc | ✅ done |
| T2 — Repo skeleton, .gitignore, root README | ✅ done |
| T3 — .NET backend skeleton (SPA host + /api) | ✅ done |
| T4 — SvelteKit skeleton (adapter-static) | ✅ done |
| T5 — Local development (compose + Postgres) | ✅ done — `docker compose up` verified: postgres healthy, `/api/health` 200 |
| T6 — Single-container Dockerfile | ✅ done — `docker build`/`run` verified: `/api/health` 200, `/` serves SPA HTML |
| T7 — Terraform bootstrap | ✅ done — real `terraform apply` succeeded against `babytabs-prod-501218` (state bucket, APIs, Artifact Registry, WIF, deploy SA, budget alerts all created) |
| T8 — Terraform runtime | ✅ done — real `terraform apply` succeeded (Cloud Run service, Secret Manager container, runtime SA IAM, domain mapping for `baby.example.com` all created); DNS records added, cert provisioning in progress; Cloud Run currently serving a placeholder image pending T9/T10 CI/CD |
| T9 — GitHub Actions CI | ✅ done — actionlint clean; local re-runs all passed: backend `dotnet test` 3/3, frontend `npm run build` success, `terraform fmt -check`/`validate`/`test` 4+9 passing across both infra modules; no secrets referenced anywhere in the workflow; first real PR will be the true end-to-end confirmation (sandbox cannot trigger a live Actions run) |
| T10 — GitHub Actions CD | ✅ done — deploy.yml fires on `workflow_run` trigger; build+push (SHA + `latest` tags) to Artifact Registry, `gcloud run deploy` to Cloud Run, keyless WIF auth; actionlint clean; no service-account keys committed |
| T11 — Post-deploy smoke check | ✅ done — `scripts/smoke.sh` verified locally: exits 0 on first 200, exits non-zero after 10×5s exhaustion; `deploy.yml` smoke-check step placed after `gcloud run deploy`, no `continue-on-error` suppression, targets `https://${{ vars.APP_DOMAIN }}` (custom domain) |

Update this table (and nowhere else) as tasks complete — it's the persistent source of truth
for progress, survives devcontainer rebuilds and new sessions since it's committed to git.

## Task order & dependencies
```
T1 design ───┐
T2 skeleton ─┼─> T3 backend ─┐
             └─> T4 frontend ┴─> T5 local-dev
                                └─> T6 docker ─┐
T2 ─> T7 tf-bootstrap ──────────────> T8 tf-runtime ─┐
T3,T4,T7,T8 ─> T9 CI                                  │
T6,T7,T8,T9 ─────────────────────────> T10 CD ─> T11 smoke
```
T1 and T2 have no dependencies — start there. T7 (bootstrap) can run in parallel with the
backend/frontend track.

---

## Tasks

### T1 — Architecture & deploy-flow design doc  · area: design · depends: none
**Goal:** capture the approved design so contributors need no reverse-engineering.
**Deliverable:** `docs/architecture.md` describing the single-container runtime, the GCP
resource list + how they connect, the local-dev story, and the CI→CD flow (build image →
Artifact Registry → `terraform apply` → Cloud Run, keyless via WIF); include an ASCII/mermaid
diagram and the database cost note.
**Gate:** doc exists, renders, resource names match the contracts above.

### T2 — Repo skeleton, .gitignore, root README  · area: folder structure · depends: none
**Goal:** the monorepo tree exists.
**Deliverable:** create `backend/`, `frontend/`, `infra/`, `docker/`, `.github/workflows/`
(with `.gitkeep`/stub where empty); extend `.gitignore` for .NET (`bin/`,`obj/`), Node
(`node_modules/`,`.svelte-kit/`,`build/`), Terraform (`.terraform/`,`*.tfstate*`); create root
`README.md` linking `docs/mvp.md`, `docs/architecture.md`, with run-local + deploy sections.
Leave `docs/` and `.devcontainer/` untouched.
**Gate:** a dummy `obj/` file shows ignored in `git status`; tree matches the structure.

### T3 — .NET backend skeleton (SPA host + /api)  · area: folder structure · depends: T2
**Goal:** minimal .NET app serving SPA + API seam.
**Deliverable:** web app that exposes `GET /api/health` → `200` (default ASP.NET Core health-
check response), serves static SPA
files with fallback to `index.html` for non-`/api` routes, and binds `PORT` +
`ConnectionStrings__Default` from config (no DB calls yet). One smoke test on `/api/health`.
**Behaviors:** `/api/health`=200; deep link `/x/y`=SPA index (not 404); `/api/unknown`=404.
**Gate:** `dotnet test backend/` green; `curl /api/health`=200.

### T4 — SvelteKit skeleton (adapter-static)  · area: folder structure · depends: T2
**Goal:** static-buildable frontend wired to the API.
**Deliverable:** SvelteKit app with `@sveltejs/adapter-static` (SPA fallback `index.html`),
placeholder home page that calls `GET /api/health` and shows the result; document the build
output path so T3/T6 agree.
**Gate:** `npm run build` in `frontend/` exits 0, emits static output + `index.html`.

### T5 — Local development (compose + Postgres)  · area: glue · depends: T3, T4
**Goal:** one command runs everything locally.
**Deliverable:** `docker-compose.yml` bringing up Postgres + app, backend pointed at compose
Postgres via `ConnectionStrings__Default`; document dev flow in `README.md`/`.devcontainer/`.
**Gate:** `docker compose up` → `curl localhost:<port>/api/health`=200; Postgres reachable.

### T6 — Single-container Dockerfile  · area: glue · depends: T3, T4
**Goal:** one image serves SPA + API.
**Deliverable:** `docker/Dockerfile`, multi-stage — build SvelteKit static → build/publish
.NET → runtime stage copies SPA into the served location and runs API on `PORT` (8080).
**Gate:** `docker build -f docker/Dockerfile .` ok; run → `curl /api/health`=200, `curl /`=SPA HTML.

### T7 — Terraform bootstrap (state, APIs, Artifact Registry, WIF)  · area: infrastructure · depends: T2
**Goal:** one-time GCP prerequisites, keyless CI trust.
**Deliverable:** `infra/bootstrap/` provisioning GCS state bucket `babytabs-tf-state` (document
local-state-then-migrate to resolve the bootstrap chicken-and-egg), enable APIs (Run, Artifact
Registry, Secret Manager, IAM Credentials), Artifact Registry `babytabs`, and a
**WIF** pool `github-pool` + provider `github` with a deploy SA whose trust is **scoped to
`waldemarsson/babytabs`** (+ `main`). Output WIF provider name + SA email.
**Gate:** `terraform -chdir=infra/bootstrap init && validate` pass; `plan` shows expected
resources (no real apply); WIF condition restricts to the repo; no SA key created.

### T8 — Terraform runtime (Cloud Run, Neon, Secret Manager)  · area: infrastructure · depends: T6, T7
**Goal:** the runtime infra.
**Deliverable:** `infra/` root module (remote backend = bootstrap bucket): Secret Manager
`babytabs-db-url`; Cloud Run `babytabs` wired to the Artifact Registry image, with
`ConnectionStrings__Default` from the secret and `min_instances = 0`, connecting to Neon over
the network via that connection string. Historical note: the first T8 cut used Cloud SQL and was
later superseded by Neon. Output `service_url`.
**Gate:** `terraform -chdir=infra init && validate` pass; `plan` shows expected resources (no
real apply); secret referenced not inlined; min instances 0.

### T9 — GitHub Actions CI (PR build + test)  · area: deploy flow · depends: T3, T4, T7, T8
**Goal:** PRs are gated.
**Deliverable:** `.github/workflows/ci.yml` on `pull_request`: setup .NET+Node, build backend +
`dotnet test`, `npm ci && npm run build`, `terraform fmt -check` + `validate` on both modules.
No cloud auth (free/fast).
**Gate:** `actionlint`/YAML lint passes; workflow covers backend test + frontend build + tf validate.

### T10 — GitHub Actions CD (build → push → apply → deploy) via WIF  · area: deploy flow · depends: T6, T7, T8, T9
**Goal:** merges to `main` ship.
**Deliverable:** `.github/workflows/deploy.yml` on `push:main`: auth via
`google-github-actions/auth` using T7's WIF provider+SA (`id-token: write`, no keys), build the
single image, push to Artifact Registry `babytabs` tagged with commit SHA, `terraform -chdir=
infra apply` (deploys to Cloud Run), then run the smoke check.
**Gate:** YAML lint passes; grep confirms WIF-only auth (no key file) and correct resource names.

### T11 — Post-deploy smoke check  · area: deploy flow · depends: T8, T10
**Goal:** fail the deploy if the service is unhealthy.
**Deliverable:** `scripts/smoke.sh <base-url>` (called by `deploy.yml`) curls `<base-url>/api/health`
with up to 10 retries at 5-second intervals (~50s max); exits 0 on the first HTTP 200, non-zero if
no attempt succeeds. `deploy.yml` calls it as `scripts/smoke.sh "https://${{ vars.APP_DOMAIN }}"` —
targeting the production custom domain, not the Cloud Run `*.run.app` URL. Requires repo variable
`APP_DOMAIN` (e.g. `baby.example.com`) in addition to T10's three variables. Script is also locally
runnable: `scripts/smoke.sh <any-url>` against a local HTTP server for verification without GCP.
**Gate:** `scripts/smoke.sh <url>` exits 0 vs a 200 health body, non-zero otherwise (locally
testable, no real GCP).

---

## Acceptance criteria → tasks
| AC | Meaning | Task(s) |
|----|---------|---------|
| AC1 | Folder structure documented, existing dirs preserved | T2 |
| AC2 | Architecture/setup doc exists | T1 |
| AC3 | One-command local dev | T5 |
| AC4 | Single image serves SPA + `/api` | T6 |
| AC5 | Terraform defines all resources, plan valid | T7, T8 |
| AC6 | CI builds + tests on PR | T9 |
| AC7 | CD builds/pushes/applies/deploys via WIF | T10 |
| AC8 | Post-deploy smoke over HTTPS | T11 |

## Risks
- Database cost posture now depends on Neon pricing tiers; keep an eye on usage/egress, but there
  is no Cloud SQL standing-cost floor in GCP runtime Terraform.
- **Bootstrap chicken-and-egg** — T7 sequences local-state then migrate.
- **WIF scope** — restrict trust to this repo/branch (T7 gate).
- **SPA fallback vs API 404** — `/api/*` must not fall through to `index.html` (T3 behavior).
- **Single-container coupling** — frontend+backend ship together; acceptable for MVP.
