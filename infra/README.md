# Terraform runtime module

This module declares BabyTabs runtime infrastructure in GCP:

- Cloud SQL PostgreSQL instance `babytabs-pg`
- Database `babytabs` and SQL user `babytabs` (password from `random_password`)
- Secret Manager secret `babytabs-db-url` containing the Terraform-built Unix-socket connection string
- Runtime service account `babytabs-run` with scoped IAM (`secretAccessor` on the secret + `cloudsql.client`)
- Cloud Run v2 service `babytabs` wired to Cloud SQL + secret-based `ConnectionStrings__Default`
- Public invoker binding for unauthenticated HTTPS access

## Backend flow (bootstrap chicken-and-egg)

The remote backend bucket is created by `infra/bootstrap`. For first runtime apply:

1. Keep `backend.tf` commented out and run with local state.
2. After first successful apply, uncomment the `backend "gcs"` block (bucket `babytabs-tf-state`, prefix `terraform/runtime`).
3. Run `terraform init -migrate-state` (or equivalent `-backend-config`) to move state to GCS.

## Local/offline gates

These pass without real GCP credentials:

- `terraform -chdir=infra init -backend=false`
- `terraform -chdir=infra validate`
- `terraform fmt -check -recursive infra`
- `terraform -chdir=infra test`

## Offline caveat for plan/apply

`terraform plan` / `terraform apply` require real GCP credentials and project access, so they are
not expected to work in this offline environment.

## Cost note (Cloud SQL)

Cloud SQL has standing cost and does not scale to zero. When the environment is idle, run
`terraform destroy` to avoid ongoing instance charges. This module defaults
`db_deletion_protection = false` to make destroy-when-idle practical.

## Outputs and downstream consumers

- `service_url` — consumed by deployment/smoke flows (T10/T11) after runtime apply.

## API ownership

Required APIs are enabled by `infra/bootstrap`; this runtime module intentionally does not declare
`google_project_service` resources.
