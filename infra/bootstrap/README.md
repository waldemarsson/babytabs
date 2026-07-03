# Terraform bootstrap module

This module declares one-time GCP bootstrap prerequisites for BabyTabs:

- Project API enablement
- Terraform state bucket (`babytabs-tf-state`)
- Artifact Registry Docker repo (`babytabs`)
- Workload Identity Federation (`github-pool` / `github`)
- Deploy service account and scoped IAM
- Monthly budget alert with email notifications

## Bootstrap flow (chicken-and-egg)

The remote state bucket is created by this module, so first run uses local state:

1. Keep `backend.tf` commented out.
2. Run the module with local state and apply in a real GCP environment.
3. Uncomment the `backend "gcs"` block in `backend.tf`.
4. Run `terraform init -migrate-state` to move local state into `babytabs-tf-state`.

## Local/offline gates

These commands are expected to pass locally without GCP credentials:

- `terraform -chdir=infra/bootstrap init -backend=false`
- `terraform -chdir=infra/bootstrap validate`
- `terraform fmt -check -recursive infra/bootstrap`
- `terraform -chdir=infra/bootstrap test` (mock-provider unit tests in `tests/`, no credentials needed)

## Offline caveat for plan/apply

`terraform plan` / `terraform apply` require a real GCP project and credentials, so they cannot
complete in this offline environment. That is expected for this task.

## Outputs and downstream consumers

- `workload_identity_provider` — set as GitHub Actions repo variable `WIF_PROVIDER`
  (Settings → Secrets and variables → Actions → Variables) for `deploy.yml` WIF auth
- `deploy_service_account_email` — set as GitHub Actions repo variable `DEPLOY_SA_EMAIL`
  for the same workflow
- `state_bucket_name` — consumed by T8 runtime Terraform backend config
- `artifact_registry_repository` — consumed by T8 runtime image/repository wiring and T10 deploy flow
- `budget_name` — resource name of the project budget alert, informational

Also set the following GitHub Actions repo variables (Settings → Secrets and variables → Actions →
Variables); these are not Terraform outputs but are required by `deploy.yml`:

- `GCP_PROJECT_ID` — your GCP project id.
- `APP_DOMAIN` — the production custom domain (e.g. `baby.kaktus.nu`); consumed by the
  post-deploy smoke-check step to curl `https://<APP_DOMAIN>/api/v1/health/ready`.

## Budget alerting

- Requires `var.billing_account` (no default — the project's GCP Billing Account ID,
  format `XXXXXX-XXXXXX-XXXXXX`). Applying this module requires `roles/billing.admin`
  (or equivalent) on that billing account, since `google_billing_budget` is scoped to
  the billing account rather than the project.
- Default monthly budget: `200 SEK` (`var.monthly_budget_amount` /
  `var.monthly_budget_currency`), alerts at
  `50/70/90/100%` of that amount (`var.budget_alert_thresholds`), delivered via email
  (`var.budget_alert_emails`, default `gcp@kaktus.nu`) using Cloud Monitoring
  notification channels.
