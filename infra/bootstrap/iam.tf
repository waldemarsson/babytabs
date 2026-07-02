locals {
  deploy_service_account_roles = toset([
    "roles/artifactregistry.writer",
    "roles/run.admin",
    "roles/cloudsql.admin",
    "roles/secretmanager.admin",
    "roles/iam.serviceAccountUser",
  ])
}

resource "google_project_iam_member" "deploy" {
  for_each = local.deploy_service_account_roles

  project = var.project_id
  role    = each.value
  member  = "serviceAccount:${google_service_account.deploy.email}"
}

# Scoped to the state bucket only (not project-wide storage.admin) so the
# deploy SA can read/write Terraform state without admin rights over every
# bucket in the project.
resource "google_storage_bucket_iam_member" "deploy_state_bucket" {
  bucket = google_storage_bucket.terraform_state.name
  role   = "roles/storage.objectAdmin"
  member = "serviceAccount:${google_service_account.deploy.email}"
}
