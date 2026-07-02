resource "google_storage_bucket" "terraform_state" {
  name                        = "babytabs-tf-state"
  project                     = var.project_id
  location                    = var.region
  force_destroy               = false
  uniform_bucket_level_access = true

  versioning {
    enabled = true
  }

  depends_on = [
    google_project_service.required["storage.googleapis.com"],
  ]
}
