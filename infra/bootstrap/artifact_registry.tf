resource "google_artifact_registry_repository" "babytabs" {
  project       = var.project_id
  location      = var.region
  repository_id = "babytabs"
  format        = "DOCKER"

  # CI pushes a new tag per commit SHA on every merge (plus "latest") and
  # never deletes old ones, so without cleanup the repo's storage cost grows
  # unbounded. Keep only the most recent tagged images and sweep untagged
  # digests (produced when "latest" is retagged) quickly.
  cleanup_policy_dry_run = false

  cleanup_policies {
    id     = "keep-recent-tagged"
    action = "KEEP"

    most_recent_versions {
      keep_count = 5
    }
  }

  cleanup_policies {
    id     = "delete-untagged"
    action = "DELETE"

    condition {
      tag_state  = "UNTAGGED"
      older_than = "86400s"
    }
  }

  depends_on = [
    google_project_service.required["artifactregistry.googleapis.com"],
  ]
}
