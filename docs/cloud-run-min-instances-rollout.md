# Rollout checklist — Cloud Run warm instance

End-to-end sequence for getting `min_instance_count = 1` from branch to production.
Work through it in order. The apply mechanics live in
[`runbook-cloud-run-min-instances.md`](./runbook-cloud-run-min-instances.md) — this file owns
the *sequence*, that one owns the *commands*.

**This checklist is perishable.** Once the change is applied and verified, it has served its
purpose; the runbook is the document worth keeping.

Branch: `perf/cloud-run-min-instance`.

> **Status: production is already fixed.** `min-instances = 1` was set manually in the Cloud
> Console and a revision redeployed, so the cold-start problem is solved and Phase B is no
> longer urgent. What remains is reconciliation — landing this branch so the repo matches
> production and the setting survives the next `terraform apply`.
>
> That reconciliation is not optional. A `terraform apply` from a checkout without these
> commits would revert `max_instance_count` from `3` to unbounded; see the runbook's
> "Console drift" section.

---

## The one constraint that shapes everything

`gcloud` is **not installed in the devcontainer.** Phase A can be done from there; Phase B
cannot. You'll need your Mac host or [GCP Cloud Shell](https://shell.cloud.google.com)
(which has both `gcloud` and `terraform` preinstalled).

---

## Phase A — Ship the code (devcontainer is fine)

- [ ] **1. Push the branch**
      ```bash
      git push -u origin perf/cloud-run-min-instance
      ```

- [ ] **2. Open the PR**
      ```bash
      gh pr create --fill --base main
      ```

- [ ] **3. Wait for CI**
      ```bash
      gh pr checks --watch
      ```
      CI runs `terraform fmt -check`, `validate`, and `test` over `infra/` and
      `infra/bootstrap`. All four tests pass locally with no tfvars file present — which is
      exactly CI's situation — so expect green.

- [ ] **4. Merge**
      ```bash
      gh pr merge --squash
      ```

> ⚠️ **Merging does not fix your cold starts.** `.github/workflows/deploy.yml` runs
> `gcloud run deploy --image`, never `terraform apply`. Merging *will* build and deploy a
> fresh app revision (unchanged code — this PR touches only `infra/` and `docs/`), which is
> normal and harmless. The scaling change lands only in Phase B.

---

## Phase B — Apply to production (needs `gcloud`)

- [ ] **5. Get on merged main**
      ```bash
      git checkout main && git pull
      ```
      Apply from `main`, not the feature branch. If you apply from the branch and the merge
      then goes sideways, production and `main` disagree with nothing recording it.

- [ ] **6. Authenticate**
      ```bash
      gcloud auth application-default login
      gcloud config set project babytabs-prod-501218
      ```

- [ ] **7. Run the apply**
      Follow [runbook section 4](./runbook-cloud-run-min-instances.md#4-apply) start to
      finish. Do not improvise this step — it covers capturing the live image, the `-var`
      pinning that stops Terraform rolling the service onto `:latest`, and the plan-diff red
      flags (a domain-mapping replacement would drop `baby.example.com` and force TLS
      re-provisioning).

      The plan must show **exactly one** attribute changing:
      ```
      ~ min_instance_count = 0 -> 1
      ```
      Anything else — stop and read the runbook's red-flag table.

---

## Phase C — Verify

- [ ] **8. Immediately after apply**
      ```bash
      scripts/smoke.sh https://baby.example.com

      gcloud run services describe babytabs --region europe-north1 \
        --format="value(spec.template.metadata.annotations['autoscaling.knative.dev/minScale'])"
      ```
      Expect `1`.

- [ ] **9. After ~24h — the real test**
      ```bash
      gcloud logging read \
        'resource.type="cloud_run_revision"
         AND resource.labels.service_name="babytabs"
         AND jsonPayload.message="Application started. Press Ctrl+C to shut down."' \
        --project babytabs-prod-501218 --freshness=24h --limit=100 \
        --format='value(timestamp)' | wc -l
      ```
      Baseline was **34 per 24h**. Expect near zero; a handful is normal (deploys,
      infrastructure moves, instance recycling).

      Full latency check and rollback instructions: runbook sections 5 and 6.

---

## If you want relief before the PR lands

This takes effect in seconds and needs no Terraform:

```bash
gcloud run services update babytabs --region europe-north1 --min-instances=1
```

The catch: it creates drift against `main` until you land the PR and apply. Acceptable as a
stopgap if you complete Phase A/B the same day — bad if it lingers, because the next
`terraform apply` silently reverts it with no warning.

---

## What to expect

The 4–8s latency bucket (34 requests/day) should disappear entirely.

Do **not** expect p50 to move much. 310ms is dominated by the ~35ms cross-region round trip
multiplied by 7 sequential queries in `EfEventService.GetTodayAsync`. That is the next piece
of work and the one fully under your control in application code — see the runbook's
"What this does not fix".

---

## Open decisions (not blocking)

| Item | Status |
|---|---|
| `lifecycle { ignore_changes = [...image] }` so Terraform stops fighting CD over the image | proposed, not applied — see runbook section 3 |
| Collapse `/today`'s 7 sequential queries | not started |
| Region colocation (Cloud Run `europe-west3` vs Neon `eu-central-1`) | investigated; Neon has no Nordic region and cannot change a project's region after creation |
