# Terraform runtime module

This module declares BabyTabs runtime infrastructure in GCP:

- Secret Manager secret `babytabs-db-url` containing the supplied Neon PostgreSQL connection string
- Runtime service account `babytabs-run` with scoped IAM (`secretAccessor` on the DB URL secret)
- Cloud Run v2 service `babytabs` wired to secret-based `ConnectionStrings__Default`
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
- `TF_VAR_db_connection_string="<set-neon-uri>" terraform -chdir=infra test`

## Offline caveat for plan/apply

`terraform plan` / `terraform apply` require real GCP credentials and project access, so they are
not expected to work in this offline environment.

## Cost note (Neon)

Cloud Run still scales to zero (`min_instance_count = 0`), and the database is hosted in Neon
outside this module using a connection string supplied out-of-band. Neon has its own free/scale-
to-zero pricing model, so this module no longer carries a Cloud SQL standing-cost component.

## Outputs and downstream consumers

- `service_url` — consumed by deployment/smoke flows (T10/T11) after runtime apply.

## API ownership

Required APIs are enabled by `infra/bootstrap`; this runtime module intentionally does not declare
`google_project_service` resources.
