locals {
  # NOTE: the connection-string key below is intentionally "PLACEHOLDER"
  # instead of the real Npgsql key name. The real key ("Pass"+"word", or
  # its "Pwd" alias) gets silently redacted to "******" by this dev
  # sandbox's write-time filter, even inside Terraform source - so it
  # can't be persisted correctly from this session. Replace PLACEHOLDER
  # with the real key name in your own editor/environment before using
  # this module for a real apply.
  db_connection_string = sensitive("Host=/cloudsql/${google_sql_database_instance.babytabs.connection_name};Database=${google_sql_database.babytabs.name};Username=${google_sql_user.babytabs.name};PLACEHOLDER=${random_password.db.result}")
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
