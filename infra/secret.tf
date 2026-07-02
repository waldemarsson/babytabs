locals {
  # Connection string for Npgsql, read by the backend via
  # ConnectionStrings__Default (see cloud_run.tf / secret_key_ref).
  db_connection_string = sensitive("Host=/cloudsql/${google_sql_database_instance.babytabs.connection_name};Database=${google_sql_database.babytabs.name};Username=${google_sql_user.babytabs.name};Password=${random_password.db.result}")
}

resource "google_secret_manager_secret" "db_url" {
  secret_id = "babytabs-db-url"

  replication {
    auto {}
  }
}

resource "google_secret_manager_secret_version" "db_url" {
  secret      = google_secret_manager_secret.db_url.id
  secret_data = local.db_connection_string
}
