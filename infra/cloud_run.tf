locals {
  image = var.image != "" ? var.image : "${var.region}-docker.pkg.dev/${var.project_id}/babytabs/babytabs:latest"
}

resource "google_cloud_run_v2_service" "babytabs" {
  name     = "babytabs"
  location = var.region

  template {
    service_account = google_service_account.run.email

    scaling {
      min_instance_count = 0
    }

    volumes {
      name = "cloudsql"

      cloud_sql_instance {
        instances = [google_sql_database_instance.babytabs.connection_name]
      }
    }

    containers {
      image = local.image

      ports {
        container_port = 8080
      }

      volume_mounts {
        name       = "cloudsql"
        mount_path = "/cloudsql"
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
