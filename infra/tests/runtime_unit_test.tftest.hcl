# Plan-mode, mock-provider unit tests for infra/ runtime. No GCP credentials or
# real resources are used. Under mock providers, some computed attributes
# (notably Cloud SQL `connection_name` and Cloud Run `uri`) remain unknown, so
# tests assert wiring/structure and fixed names rather than real deployed values.

mock_provider "google" {
  mock_resource "google_sql_database_instance" {
    defaults = {
      id              = "projects/mock-project/instances/babytabs-pg"
      name            = "babytabs-pg"
      connection_name = "mock-project:europe-north1:babytabs-pg"
    }
  }

  mock_resource "google_sql_database" {
    defaults = {
      id = "projects/mock-project/instances/babytabs-pg/databases/babytabs"
    }
  }

  mock_resource "google_sql_user" {
    defaults = {
      id = "mock-project/babytabs-pg/babytabs"
    }
  }

  mock_resource "google_secret_manager_secret" {
    defaults = {
      id        = "projects/mock-project/secrets/babytabs-db-url"
      name      = "projects/mock-project/secrets/babytabs-db-url"
      secret_id = "babytabs-db-url"
    }
  }

  mock_resource "google_secret_manager_secret_version" {
    defaults = {
      id = "projects/mock-project/secrets/babytabs-db-url/versions/1"
    }
  }

  mock_resource "google_service_account" {
    defaults = {
      id    = "projects/mock-project/serviceAccounts/babytabs-run@mock-project.iam.gserviceaccount.com"
      email = "babytabs-run@mock-project.iam.gserviceaccount.com"
    }
  }

  mock_resource "google_secret_manager_secret_iam_member" {
    defaults = {
      id = "projects/mock-project/secrets/babytabs-db-url/roles/secretmanager.secretAccessor/serviceAccount:babytabs-run@mock-project.iam.gserviceaccount.com"
    }
  }

  mock_resource "google_project_iam_member" {
    defaults = {
      id = "mock-project/roles/cloudsql.client/serviceAccount:babytabs-run@mock-project.iam.gserviceaccount.com"
    }
  }

  mock_resource "google_cloud_run_v2_service" {
    defaults = {
      id       = "projects/mock-project/locations/europe-north1/services/babytabs"
      name     = "babytabs"
      location = "europe-north1"
      uri      = "https://babytabs-mock.run.app"
    }
  }

  mock_resource "google_cloud_run_v2_service_iam_member" {
    defaults = {
      id = "projects/mock-project/locations/europe-north1/services/babytabs/roles/run.invoker/allUsers"
    }
  }
}

mock_provider "random" {
  mock_resource "random_password" {
    defaults = {
      id     = "mock-random-password"
      result = "MockGeneratedPassword123"
    }
  }
}

variables {
  project_id = "mock-project"
}

run "database_resources_match_contract" {
  command = plan

  assert {
    condition     = google_sql_database_instance.babytabs.name == "babytabs-pg"
    error_message = "Cloud SQL instance must be named babytabs-pg"
  }

  assert {
    condition     = can(regex("^POSTGRES", google_sql_database_instance.babytabs.database_version))
    error_message = "Cloud SQL instance must be PostgreSQL"
  }

  assert {
    condition     = google_sql_database_instance.babytabs.settings[0].tier == var.db_tier
    error_message = "Cloud SQL tier must follow var.db_tier"
  }

  assert {
    condition     = google_sql_database_instance.babytabs.settings[0].availability_type == "ZONAL"
    error_message = "Cloud SQL availability must be zonal"
  }

  assert {
    condition     = google_sql_database_instance.babytabs.deletion_protection == var.db_deletion_protection
    error_message = "Cloud SQL deletion_protection must follow var.db_deletion_protection"
  }

  assert {
    condition     = google_sql_database.babytabs.name == "babytabs"
    error_message = "Cloud SQL database must be named babytabs"
  }

  assert {
    condition     = google_sql_user.babytabs.name == "babytabs"
    error_message = "Cloud SQL user must be named babytabs"
  }
}

run "secret_and_runtime_sa_are_least_privilege" {
  command = plan

  assert {
    condition     = google_secret_manager_secret.db_url.secret_id == "babytabs-db-url"
    error_message = "Secret id must be babytabs-db-url"
  }

  assert {
    condition     = issensitive(local.db_connection_string)
    error_message = "Connection string local must be marked sensitive"
  }

  assert {
    condition     = google_secret_manager_secret_iam_member.run_accessor.role == "roles/secretmanager.secretAccessor"
    error_message = "Runtime SA must get secret accessor on the DB URL secret"
  }

  assert {
    condition     = google_project_iam_member.run_cloudsql.role == "roles/cloudsql.client"
    error_message = "Runtime SA must get roles/cloudsql.client"
  }

  assert {
    condition     = google_project_iam_member.run_cloudsql.role != "roles/editor" && google_project_iam_member.run_cloudsql.role != "roles/owner" && !can(regex("\\.admin$", google_project_iam_member.run_cloudsql.role))
    error_message = "Runtime SA must not receive broad admin/editor/owner project roles"
  }
}

run "cloud_run_uses_secret_reference_and_cloud_sql" {
  command = plan

  assert {
    condition     = google_cloud_run_v2_service.babytabs.name == "babytabs"
    error_message = "Cloud Run service must be named babytabs"
  }

  assert {
    condition     = google_cloud_run_v2_service.babytabs.template[0].scaling[0].min_instance_count == 0
    error_message = "Cloud Run min_instance_count must be 0"
  }

  assert {
    condition     = google_cloud_run_v2_service.babytabs.template[0].containers[0].image == "europe-north1-docker.pkg.dev/mock-project/babytabs/babytabs:latest"
    error_message = "Cloud Run image should resolve to the default Artifact Registry image when var.image is empty"
  }

  assert {
    condition     = length(google_cloud_run_v2_service.babytabs.template[0].volumes) == 1
    error_message = "Cloud Run must attach a Cloud SQL volume"
  }

  assert {
    condition     = length([for e in google_cloud_run_v2_service.babytabs.template[0].containers[0].env : e if e.name == "ConnectionStrings__Default"]) == 1
    error_message = "Cloud Run must set ConnectionStrings__Default"
  }

  assert {
    condition     = alltrue([for e in google_cloud_run_v2_service.babytabs.template[0].containers[0].env : length(e.value_source) > 0 && length(e.value_source[0].secret_key_ref) > 0 if e.name == "ConnectionStrings__Default"])
    error_message = "ConnectionStrings__Default must come from Secret Manager via secret_key_ref"
  }

  assert {
    condition     = alltrue([for e in google_cloud_run_v2_service.babytabs.template[0].containers[0].env : e.value_source[0].secret_key_ref[0].version == "latest" if e.name == "ConnectionStrings__Default"])
    error_message = "ConnectionStrings__Default secret ref should use latest version"
  }

  assert {
    condition     = alltrue([for e in google_cloud_run_v2_service.babytabs.template[0].containers[0].env : try(e.value, null) == null if e.name == "ConnectionStrings__Default"])
    error_message = "ConnectionStrings__Default must not inline a plaintext env value"
  }

  assert {
    condition     = google_cloud_run_v2_service_iam_member.public.role == "roles/run.invoker" && google_cloud_run_v2_service_iam_member.public.member == "allUsers"
    error_message = "Cloud Run public invoker must grant roles/run.invoker to allUsers"
  }

}

run "image_override_is_honored" {
  command = plan

  variables {
    image = "europe-north1-docker.pkg.dev/mock-project/babytabs/babytabs:sha-deadbeef"
  }

  assert {
    condition     = google_cloud_run_v2_service.babytabs.template[0].containers[0].image == "europe-north1-docker.pkg.dev/mock-project/babytabs/babytabs:sha-deadbeef"
    error_message = "Cloud Run image must follow var.image when override is provided"
  }
}
