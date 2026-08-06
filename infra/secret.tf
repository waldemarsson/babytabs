resource "google_secret_manager_secret" "db_url" {
  secret_id = "babytabs-db-url"

  replication {
    auto {}
  }
}

resource "google_secret_manager_secret" "resend_api_key" {
  secret_id = "babytabs-resend-api-key"

  replication {
    auto {}
  }
}

# Same arrangement as the DB URL below: the Resend API key's value is added
# out-of-band, never through Terraform (a value in state is a value in the
# state bucket). Add it with:
#   gcloud secrets versions add babytabs-resend-api-key --data-file=-
#
# A version must exist BEFORE the apply that creates the revision. cloud_run.tf
# projects this secret as Email__ApiKey at version "latest", and Cloud Run
# resolves that when it creates the revision — with no version the revision
# never becomes ready and the apply fails. The app's log-only email sender
# (DependencyInjection.AddEmailSender) covers an unset Email__ApiKey, which is
# how local development runs; it is not reachable from this deployment, because
# the container never starts without the secret. See
# docs/runbook-resend-sending-domain.md.

# The secret's value (the Neon connection string) is intentionally NOT
# managed by Terraform. Add it manually in the GCP Console (Secret Manager
# > babytabs-db-url > New Version) or via `gcloud secrets versions add
# babytabs-db-url --data-file=-` after a real apply. Cloud Run reads the
# "latest" version at container start (see cloud_run.tf), so a version
# must exist there before the service can start successfully.
