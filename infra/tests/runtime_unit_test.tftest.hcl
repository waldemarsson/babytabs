# Plan-mode, mock-provider unit tests for infra/ runtime. No GCP credentials or
# real resources are used.

mock_provider "google" {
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

variables {
  project_id           = "mock-project"
  db_connection_string = "postgresql://dummy-neon-host/db"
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
    condition     = google_secret_manager_secret_version.db_url.secret_data == local.db_connection_string
    error_message = "Secret version data must come from local.db_connection_string"
  }

  assert {
    condition     = google_secret_manager_secret_iam_member.run_accessor.role == "roles/secretmanager.secretAccessor"
    error_message = "Runtime SA must get secret accessor on the DB URL secret"
  }

  assert {
    condition     = !strcontains(file("${path.root}/iam.tf"), "roles/cloudsql.client")
    error_message = "Runtime SA must not get roles/cloudsql.client"
  }

  assert {
    condition     = length(regexall("roles/(?:editor|owner)", file("${path.root}/iam.tf"))) == 0 && length(regexall("roles/[A-Za-z0-9.]+\\.admin", file("${path.root}/iam.tf"))) == 0
    error_message = "Runtime SA must not receive broad admin/editor/owner project roles"
  }
}

run "cloud_run_uses_secret_reference" {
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
    condition     = length(google_cloud_run_v2_service.babytabs.template[0].volumes) == 0
    error_message = "Cloud Run must not attach a Cloud SQL volume"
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
    condition     = alltrue([for e in google_cloud_run_v2_service.babytabs.template[0].containers[0].env : e.value_source[0].secret_key_ref[0].secret == "babytabs-db-url" if e.name == "ConnectionStrings__Default"])
    error_message = "ConnectionStrings__Default must reference babytabs-db-url"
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
