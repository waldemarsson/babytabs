resource "google_artifact_registry_repository" "babytabs" {
  project       = var.project_id
  location      = var.region
  repository_id = "babytabs"
  format        = "DOCKER"

  depends_on = [
    google_project_service.required["artifactregistry.googleapis.com"],
  ]
}
