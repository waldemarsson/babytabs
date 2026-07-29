# Runbook — Cloud Run warm instance (`min_instance_count = 0 → 1`)

Operational instructions for applying the scaling change in `infra/cloud_run.tf`.
Written for a manual `terraform apply` from a workstation, because the CD pipeline
does **not** run Terraform (see [Why CI won't do this for you](#why-ci-wont-do-this-for-you)).

> Rolling this out for the first time? Start from
> [`cloud-run-min-instances-rollout.md`](./cloud-run-min-instances-rollout.md), which sequences
> the push/PR/merge steps around this procedure. Come back here for section 4 onward.

---

## 1. What changed and why

| File | Change |
|---|---|
| `infra/cloud_run.tf` | `min_instance_count` `0` → `1` |
| `infra/tests/runtime_unit_test.tftest.hcl` | assertion updated to expect `1` |
| `infra/README.md` | cost note updated |

**Evidence.** 24h of production logs (`run.googleapis.com/requests`, 336 requests) showed a
bimodal latency distribution — p50 310ms but p90 5.4s:

| bucket | requests |
|---|---|
| <0.5s | 229 |
| 0.5–1s | 33 |
| 1–4s | 37 |
| **4–8s** | **34** |
| >8s | 3 |

There were exactly **34 container cold starts** in that window, each ~5–6s from container
start to `Application started`. 34 of the 37 requests over 4s occurred within 20s of an
`Application started` — a one-for-one match with the 4–8s bucket. The tell is that
`GET /robots.txt` took 5.6s and `GET /` had a 5.4s p50: those are static responses with no
database access, so that time is container boot, not query latency.

Instances were living only 15–30 minutes before shutdown, so any user returning after a
gap paid the full ~6s.

**What this does not fix** — tracked separately, do not expect these to improve:

- ~35ms round-trip on *every* query. Cloud Run is in `europe-north1` (Finland, GCP); Neon is
  in `eu-central-1` (Frankfurt, AWS). A bare `SELECT 1` measured 40ms p50.
- `GET /today` issuing 7 sequential queries (`EfEventService.GetTodayAsync`), ~250ms of its
  319ms p50.
- Neon's own autosuspend. The three >8s outliers were Neon cold-waking, not Cloud Run
  (`Npgsql.NpgsqlException: The operation has timed out`, 23:45 UTC). A warm Cloud Run
  instance keeps the process resident but **CPU is throttled between requests**
  (`cpu_idle` defaults to `true` and is deliberately left alone), so pool keepalives do not
  reliably fire. If Neon wake-ups persist, fix them in Neon's autosuspend settings.

---

## 2. Before you start

| Requirement | Check |
|---|---|
| Terraform ≥ 1.5 (CI pins 1.15.7) | `terraform version` |
| gcloud authenticated | `gcloud auth application-default login` |
| Project access to `babytabs-prod-501218` | `gcloud config set project babytabs-prod-501218` |
| Remote state reachable (`gs://babytabs-tf-state`, prefix `terraform/runtime`) | step 4 below |

---

## 3. ⚠️ Read this before running apply — Terraform and CD both think they own the image

`infra/terraform.tfvars` (gitignored, so CI never sees it) now sets only `project_id`. With
`var.image` empty, `local.image` resolves to the module default — the **`:latest`** tag.

Production does not run `:latest`. `deploy.yml` deploys by commit SHA
(`babytabs:<sha>`), so Terraform will always see the live image as drift and try to move the
service to `:latest`.

**A bare `terraform apply` therefore rolls the service onto a revision you did not review.**
Usually harmless — the pipeline pushes `:latest` and `:<sha>` from the same build, so the
code is normally identical — but not if a deploy has landed since you last looked, and it
creates an unnecessary revision either way.

The procedure below pins the image to whatever is *actually deployed* on every plan and
apply. Do not skip the `-var` flag.

> **Historical note.** This file previously pinned
> `image = "us-docker.pkg.dev/cloudrun/container/hello"` — Google's placeholder container,
> left over from the first apply. A bare `terraform apply` would have replaced the running
> service with a hello-world page. That line has been removed; if you are working from an
> older checkout or a colleague's machine, check for it before applying.

**The durable fix** (not yet applied) is to stop Terraform managing a field CD owns:
> ```hcl
> lifecycle {
>   ignore_changes = [template[0].containers[0].image]
> }
> ```
> With that in place the `-var` pinning in step 4 becomes unnecessary and plans go quiet.

---

## 4. Apply

### Step 1 — capture the live image

```bash
cd infra

LIVE_IMAGE=$(gcloud run services describe babytabs \
  --region europe-north1 \
  --project babytabs-prod-501218 \
  --format='value(spec.template.spec.containers[0].image)')

echo "$LIVE_IMAGE"
```

Expect something like
`europe-north1-docker.pkg.dev/babytabs-prod-501218/babytabs/babytabs:<sha>`.

**If this prints empty or prints `.../cloudrun/container/hello`, stop.** Empty means the
format path is wrong for your gcloud version — fall back to
`gcloud run services describe babytabs --region europe-north1 --format=yaml` and read the
image by eye. Do not proceed with an unset `LIVE_IMAGE`.

### Step 2 — init

```bash
terraform init
```

State is remote (`backend "gcs"` is already uncommented in `backend.tf`), so this needs
credentials. If it prompts about migrating state, stop — that means something is off; state
was migrated long ago.

### Step 3 — offline gates

```bash
terraform fmt -check -recursive .
terraform validate
terraform test
```

`terraform test` must report **4 passed, 0 failed**. The suite supplies its own
`project_id = "mock-project"` (`tests/runtime_unit_test.tftest.hcl:51`) and needs no
credentials or variable overrides.

> If `terraform test` fails the image assertion with a diff mentioning
> `cloudrun/container/hello`, your `terraform.tfvars` still carries the old `image` pin — see
> the historical note in section 3. Remove that line.

### Step 4 — plan, and read it carefully

```bash
terraform plan -var "image=$LIVE_IMAGE" -out=minscale.tfplan
```

**Two results are acceptable:**

```
~ template {
    ~ scaling {
        ~ min_instance_count = 0 -> 1        # not yet applied
```

or `Plan: 0 to add, 0 to change, 0 to destroy` — which means min-instances was already set
out-of-band (Console or `gcloud run services update`) and Terraform agrees. **A no-op plan is
success, not failure.** Verify with step 8 rather than forcing a change.

Stop and investigate anything else:

| Symptom | Meaning |
|---|---|
| `image` changing | `LIVE_IMAGE` was empty or wrong — go back to step 1 |
| `google_cloud_run_domain_mapping` being replaced | would drop `baby.example.com` and force TLS re-provisioning (up to ~24h) |
| Secret or IAM resources changing | out of scope for this change |
| **any attribute going `-> null`** | Console-set field this module doesn't declare — see below |
| `- client = "cloud-console" -> null` | the service has been edited in the Console; expect drift |

### Console drift — the failure mode this actually hit

This service has been edited through the GCP Console, so the live config carries fields
Terraform never declared. Terraform treats those as *removals*.

The first real plan tried to delete `template.scaling.max_instance_count = 3`, which would
have raised the ceiling to Cloud Run's default of **100 instances**. Each instance opens its
own Npgsql pool against Neon, which enforces a connection limit — that apply would have
traded occasional cold starts for connection exhaustion under load.

`max_instance_count = 3` and the container `name` are now declared in `infra/cloud_run.tf`,
and `terraform test` asserts the cap so CI catches its removal. If a future plan shows
another `-> null`, do the same thing: **declare the value in the module, don't apply the
deletion.**

One removal is expected and benign — the top-level `scaling { }` block
(`min_instance_count`/`manual_instance_count`, both `0`). Effective minimum comes from
`template.scaling.min_instance_count`, so dropping the service-level block changes nothing.
Confirm with step 8 after applying.

### Step 5 — apply the saved plan

```bash
terraform apply minscale.tfplan
```

Apply the **saved plan file**, not a bare `terraform apply`. This guarantees you get exactly
what you reviewed in step 4 and re-reads no variables.

Expect ~1–2 minutes. Cloud Run creates a new revision and shifts traffic once healthy.

---

## 5. Verify

**Scaling setting took effect:**

```bash
gcloud run services describe babytabs --region europe-north1 \
  --format="value(spec.template.metadata.annotations['autoscaling.knative.dev/minScale'])"
```

Expect `1`. (Cloud Run v2 surfaces min-instances through this Knative annotation in
`gcloud run`'s default view. If the format string returns nothing, read it from the Console:
Cloud Run → babytabs → Revisions → the active revision → Minimum instances.)

**Service is actually serving the app, not the placeholder:**

```bash
scripts/smoke.sh https://baby.example.com
```

**Cold starts have stopped** — the real success metric. Wait at least an hour, ideally a full
day, then:

```bash
gcloud logging read \
  'resource.type="cloud_run_revision"
   AND resource.labels.service_name="babytabs"
   AND jsonPayload.message="Application started. Press Ctrl+C to shut down."' \
  --project babytabs-prod-501218 --freshness=24h --limit=100 --format='value(timestamp)' \
  | wc -l
```

Baseline was **34 per 24h**. After this change expect near **0** — a small number is normal
and healthy (new deploys, Cloud Run infrastructure moves, instance recycling).

Latency confirmation — the 4–8s bucket should be empty:

```bash
gcloud logging read \
  'resource.type="cloud_run_revision"
   AND resource.labels.service_name="babytabs"
   AND httpRequest.latency>="4s"' \
  --project babytabs-prod-501218 --freshness=24h --limit=50 \
  --format='value(httpRequest.latency, httpRequest.requestUrl)'
```

Remaining hits here should be Neon wake-ups (>8s, DB-backed endpoints), not static routes.
If `GET /` or `/robots.txt` still appears, the warm instance is not working.

---

## 6. Rollback

Cheapest path, no Terraform:

```bash
gcloud run services update babytabs --region europe-north1 --min-instances=0
```

Takes effect immediately. Follow up by reverting the commit so Terraform doesn't reintroduce
`1` on the next apply — otherwise you've created drift.

Full revert:

```bash
git revert <commit-sha>
cd infra
terraform plan -var "image=$LIVE_IMAGE" -out=rollback.tfplan   # verify: 1 -> 0, nothing else
terraform apply rollback.tfplan
```

---

## 7. Cost

Standing cost goes from zero to one always-on instance. Because `cpu_idle` remains `true`,
the idle instance bills at Cloud Run's reduced idle rate rather than the active rate. With
the module's default sizing (1 vCPU / 512 MiB, no `resources` block set), the order of
magnitude is **single-digit USD/month** before free-tier credits.

Treat that as an estimate, not a quote — confirm against the
[Cloud Run pricing calculator](https://cloud.google.com/products/calculator) for
`europe-north1`. A budget alert already exists in `infra/bootstrap/budget.tf`; check its
threshold still makes sense once a full billing cycle has run.

If the cost is unwelcome, the honest alternative is to accept cold starts and instead attack
the other two bottlenecks (region colocation and the `/today` query fan-out), which cost
engineering time rather than money.

---

## Why CI won't do this for you

`.github/workflows/ci.yml` runs `terraform fmt` / `validate` / `test` only — it never plans or
applies. `.github/workflows/deploy.yml` deploys with:

```
gcloud run deploy babytabs --image <sha> --region europe-north1
```

That patches **only the image** and preserves every other service setting, so
`min_instance_count = 1` will survive all future deploys once applied. It also means
Terraform changes to `infra/` are never applied automatically — merging this branch changes
nothing in production until someone runs the apply above.
