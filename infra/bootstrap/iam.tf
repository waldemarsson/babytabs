locals {
  deploy_service_account_roles = toset([
    "roles/artifactregistry.writer",
    "roles/run.admin",
    "roles/cloudsql.admin",
    "roles/secretmanager.admin",
    "roles/iam.serviceAccountUser",
    "roles/storage.admin",
  ])
}

resource "google_project_iam_member" "deploy" {
  for_each = local.deploy_service_account_roles

  project = var.project_id
  role    = each.value
  member  = "serviceAccount:${google_service_account.deploy.email}"
}
