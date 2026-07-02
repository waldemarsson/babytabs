# Terraform bootstrap module

This module declares one-time GCP bootstrap prerequisites for BabyTabs:

- Project API enablement
- Terraform state bucket (`babytabs-tf-state`)
- Artifact Registry Docker repo (`babytabs`)
- Workload Identity Federation (`github-pool` / `github`)
- Deploy service account and scoped IAM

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

- `workload_identity_provider` — consumed by T10 GitHub Actions CD auth setup
- `deploy_service_account_email` — consumed by T10 GitHub Actions CD auth setup
- `state_bucket_name` — consumed by T8 runtime Terraform backend config
- `artifact_registry_repository` — consumed by T8 runtime image/repository wiring and T10 deploy flow
