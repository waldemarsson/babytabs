resource "google_secret_manager_secret" "db_url" {
  secret_id = "babytabs-db-url"

  replication {
    auto {}
  }
}

# The secret's value (the Neon connection string) is intentionally NOT
# managed by Terraform. Add it manually in the GCP Console (Secret Manager
# > babytabs-db-url > New Version) or via `gcloud secrets versions add
# babytabs-db-url --data-file=-` after a real apply. Cloud Run reads the
# "latest" version at container start (see cloud_run.tf), so a version
# must exist there before the service can start successfully.
