resource "google_service_account" "run" {
  account_id   = "babytabs-run"
  display_name = "BabyTabs runtime service account"
}

resource "google_secret_manager_secret_iam_member" "run_accessor" {
  secret_id = google_secret_manager_secret.db_url.id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${google_service_account.run.email}"
}

# Granted per-secret rather than project-wide, so the runtime account can read
# exactly the two secrets it needs and nothing added later.
resource "google_secret_manager_secret_iam_member" "run_resend_accessor" {
  secret_id = google_secret_manager_secret.resend_api_key.id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${google_service_account.run.email}"
}

resource "google_cloud_run_v2_service_iam_member" "public" {
  project  = var.project_id
  location = google_cloud_run_v2_service.babytabs.location
  name     = google_cloud_run_v2_service.babytabs.name
  role     = "roles/run.invoker"
  member   = "allUsers"
}
