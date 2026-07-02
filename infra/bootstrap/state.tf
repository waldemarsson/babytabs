resource "google_storage_bucket" "terraform_state" {
  name                        = "babytabs-tf-state"
  project                     = var.project_id
  location                    = var.region
  force_destroy               = false
  uniform_bucket_level_access = true

  versioning {
    enabled = true
  }

  # Keep noncurrent state versions for 30 days, then expire them to bound
  # storage cost (state changes on every apply and versioning is enabled).
  lifecycle_rule {
    condition {
      num_newer_versions         = 3
      days_since_noncurrent_time = 30
    }
    action {
      type = "Delete"
    }
  }

  depends_on = [
    google_project_service.required["storage.googleapis.com"],
  ]
}
