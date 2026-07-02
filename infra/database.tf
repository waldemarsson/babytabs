resource "random_password" "db" {
  length  = 32
  special = false
}

resource "google_sql_database_instance" "babytabs" {
  name                = "babytabs-pg"
  database_version    = "POSTGRES_15"
  region              = var.region
  deletion_protection = var.db_deletion_protection

  settings {
    tier              = var.db_tier
    availability_type = "ZONAL"
    disk_type         = "PD_HDD"
    disk_size         = 10
  }
}

resource "google_sql_database" "babytabs" {
  name     = "babytabs"
  instance = google_sql_database_instance.babytabs.name
}

resource "google_sql_user" "babytabs" {
  name     = "babytabs"
  instance = google_sql_database_instance.babytabs.name
  password = random_password.db.result
}
