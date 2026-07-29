# Terraform runtime module

This module declares BabyTabs runtime infrastructure in GCP:

- Secret Manager secret `babytabs-db-url` (empty container; the connection-string
  value is added manually, not managed by Terraform)
- Runtime service account `babytabs-run` with scoped IAM (`secretAccessor` on the DB URL secret)
- Cloud Run v2 service `babytabs` wired to secret-based `ConnectionStrings__Default`
- Public invoker binding for unauthenticated HTTPS access
- Cloud Run domain mapping for the custom domain `baby.kaktus.nu` (primary documented URL)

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

## Secret value (manual step)

Terraform only creates the `babytabs-db-url` secret *container* — it does not manage the
secret's value/version. After a real apply, add the Neon connection string as a new secret
version yourself:

- GCP Console: Secret Manager > `babytabs-db-url` > "New version", or
- CLI: `gcloud secrets versions add babytabs-db-url --data-file=-` (paste the connection
  string, then Ctrl-D)

Cloud Run reads the secret's `latest` version at container start, so a version must exist
before the service will start successfully.

## Offline caveat for plan/apply

`terraform plan` / `terraform apply` require real GCP credentials and project access, so they are
not expected to work in this offline environment.

## Cost note (Neon)

Cloud Run keeps one warm instance (`min_instance_count = 1`), so this module now carries a
small standing cost — billed at the reduced idle rate, since CPU stays throttled between
requests. This buys away ~34 cold starts/day at ~5-6s each; see
`docs/runbook-cloud-run-min-instances.md` for the evidence and the rollback to `0`.

The database is hosted in Neon outside this module using a connection string supplied
out-of-band. Neon has its own free/scale-to-zero pricing model, so this module carries no
Cloud SQL standing-cost component.

## Outputs and downstream consumers

- `service_url` — the default `*.run.app` URL, always available.
- `custom_domain` / `domain_mapping_dns_records` — the mapped custom domain and the DNS
  record(s) Google expects at your DNS provider (see "Custom domain" section below).

## Custom domain (baby.kaktus.nu)

`baby.kaktus.nu` is the primary documented URL for this service, mapped via Cloud Run's
built-in domain mapping (`google_cloud_run_domain_mapping`). This is a Preview/Limited
Availability feature (not GA) — chosen over a full external Load Balancer because it has
no standing cost and is far less Terraform, matching this project's cost-minimizing MVP
scope. If production-grade GA support is needed later, migrate to a Global External
Application Load Balancer + Serverless NEG + managed cert instead.

Manual steps (cannot be done via Terraform):

1. **Verify domain ownership with Google** *before* applying this resource, e.g.:
   `gcloud domains verify baby.kaktus.nu` (or via
   [Google Search Console](https://search.google.com/search-console), using the same
   Google identity as your `gcloud` / application-default credentials). Domain mapping
   creation fails until this is done.
2. **Apply Terraform.** This creates the `google_cloud_run_domain_mapping` resource.
3. **Add the DNS record(s) at your domain's DNS provider** (wherever `kaktus.nu` is
   currently hosted — not GCP). Read the actual required record(s) from the
   `domain_mapping_dns_records` output after apply; for a subdomain like
   `baby.kaktus.nu` this is typically a `CNAME` record pointing to
   `ghs.googlehosted.com`, but always use the apply-time output as the source of truth.
4. Google auto-provisions and renews the managed TLS certificate once the DNS record is
   in place and verified; this can take up to ~24h on first setup.

## API ownership

Required APIs are enabled by `infra/bootstrap`; this runtime module intentionally does not declare
`google_project_service` resources.
