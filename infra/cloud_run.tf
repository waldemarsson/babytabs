locals {
  image = var.image != "" ? var.image : "${var.region}-docker.pkg.dev/${var.project_id}/babytabs/babytabs:latest"
}

resource "google_cloud_run_v2_service" "babytabs" {
  name     = "babytabs"
  location = var.region

  # MVP stage: allow terraform to destroy/replace the service (e.g. to swap
  # a placeholder image for the real one). Revisit before production launch.
  deletion_protection = false

  template {
    service_account = google_service_account.run.email

    # One warm instance. Scale-to-zero cost ~34 container cold starts/day, each
    # ~5-6s to `Application started` — every request in that window paid it,
    # including static ones (`GET /` p50 was 5.4s). Standing cost is the idle
    # min-instance rate, since CPU stays throttled between requests (cpu_idle
    # defaults to true and is intentionally left alone).
    scaling {
      min_instance_count = 1
    }

    containers {
      image = local.image

      ports {
        container_port = 8080
      }

      env {
        name = "ConnectionStrings__Default"

        value_source {
          secret_key_ref {
            secret  = google_secret_manager_secret.db_url.secret_id
            version = "latest"
          }
        }
      }
    }
  }
}
