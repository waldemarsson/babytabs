# Plan-mode, mock-provider unit tests for infra/bootstrap. No GCP credentials
# or real resources are used. These codify the invariants that were
# previously only verified by ad-hoc grep during implementation:
#   - WIF trust is scoped to the configured repo + main branch only
#   - the deploy SA has no project-wide storage.admin (least privilege)
#   - the deploy SA gets scoped access to the state bucket instead
#   - the expected set of GCP APIs is enabled
# Note: absence of `google_service_account_key` resources anywhere in the
# module is a static property of the .tf files, not something a plan/test
# run can assert on — keep verifying that with `grep -r
# google_service_account_key infra/bootstrap` (there should be zero matches).
# Similarly, google_service_account_iam_member.wif_user's `member` value is
# built from a mocked resource's computed `.name` attribute, which stays
# unknown during a mock-provider plan — so its repo-scoping is verified via
# `attribute_condition` above (functionally equivalent gate) plus grep.

mock_provider "google" {
  mock_resource "google_project_service" {
    defaults = {
      id = "mock-project/mock-service"
    }
  }

  mock_resource "google_artifact_registry_repository" {
    defaults = {
      id   = "projects/mock-project/locations/europe-north1/repositories/babytabs"
      name = "projects/mock-project/locations/europe-north1/repositories/babytabs"
    }
  }

  mock_resource "google_storage_bucket" {
    defaults = {
      id  = "babytabs-tf-state"
      url = "gs://babytabs-tf-state"
    }
  }

  mock_resource "google_storage_bucket_iam_member" {
    defaults = {
      id = "babytabs-tf-state/roles/storage.objectAdmin/serviceAccount:deploy@mock-project.iam.gserviceaccount.com"
    }
  }

  mock_resource "google_iam_workload_identity_pool" {
    defaults = {
      id   = "projects/mock-project/locations/global/workloadIdentityPools/github-pool"
      name = "projects/mock-project/locations/global/workloadIdentityPools/github-pool"
    }
  }

  mock_resource "google_iam_workload_identity_pool_provider" {
    defaults = {
      id   = "projects/mock-project/locations/global/workloadIdentityPools/github-pool/providers/github"
      name = "projects/mock-project/locations/global/workloadIdentityPools/github-pool/providers/github"
    }
  }

  mock_resource "google_service_account" {
    defaults = {
      id    = "projects/mock-project/serviceAccounts/babytabs-deploy@mock-project.iam.gserviceaccount.com"
      email = "babytabs-deploy@mock-project.iam.gserviceaccount.com"
      name  = "projects/mock-project/serviceAccounts/babytabs-deploy@mock-project.iam.gserviceaccount.com"
    }
  }

  mock_resource "google_service_account_iam_member" {
    defaults = {
      id = "projects/mock-project/serviceAccounts/babytabs-deploy@mock-project.iam.gserviceaccount.com/roles/iam.workloadIdentityUser/principalSet"
    }
  }

  mock_resource "google_project_iam_member" {
    defaults = {
      id = "mock-project/roles/run.admin/serviceAccount:deploy@mock-project.iam.gserviceaccount.com"
    }
  }

  mock_resource "google_monitoring_notification_channel" {
    defaults = {
      id   = "projects/mock-project/notificationChannels/1"
      name = "projects/mock-project/notificationChannels/1"
    }
  }

  mock_resource "google_billing_budget" {
    defaults = {
      id   = "billingAccounts/000000-000000-000000/budgets/mock-budget"
      name = "billingAccounts/000000-000000-000000/budgets/mock-budget"
    }
  }

  mock_data "google_project" {
    defaults = {
      project_id = "mock-project"
      number     = "123456789012"
    }
  }
}

variables {
  project_id      = "mock-project"
  billing_account = "000000-000000-000000"
}

run "defaults_are_sane" {
  command = plan

  assert {
    condition     = var.region == "europe-north1"
    error_message = "Default region should be europe-north1"
  }

  assert {
    condition     = var.github_repository == "waldemarsson/babytabs"
    error_message = "Default github_repository should be waldemarsson/babytabs"
  }
}

run "required_apis_are_enabled" {
  command = plan

  assert {
    condition     = length(google_project_service.required) == 11
    error_message = "Expected exactly 11 required services to be enabled"
  }

  assert {
    condition     = contains([for s in google_project_service.required : s.service], "cloudbilling.googleapis.com")
    error_message = "Cloud Billing API must be enabled (required by google_billing_budget)"
  }

  assert {
    condition     = contains([for s in google_project_service.required : s.service], "run.googleapis.com")
    error_message = "Cloud Run API must be enabled"
  }

  assert {
    condition     = !contains([for s in google_project_service.required : s.service], "sqladmin.googleapis.com")
    error_message = "Cloud SQL Admin API must not be enabled"
  }
}

run "wif_trust_is_scoped_to_repo_and_main" {
  command = plan

  assert {
    condition     = google_iam_workload_identity_pool_provider.github.attribute_condition == "assertion.repository == \"waldemarsson/babytabs\" && assertion.ref == \"refs/heads/main\""
    error_message = "WIF attribute_condition must restrict trust to waldemarsson/babytabs on refs/heads/main"
  }
}

run "wif_trust_scopes_to_a_different_repo_when_overridden" {
  command = plan

  variables {
    github_repository = "someorg/somerepo"
  }

  assert {
    condition     = google_iam_workload_identity_pool_provider.github.attribute_condition == "assertion.repository == \"someorg/somerepo\" && assertion.ref == \"refs/heads/main\""
    error_message = "WIF attribute_condition should follow the github_repository variable"
  }
}

run "deploy_sa_roles_are_least_privilege" {
  command = plan

  assert {
    condition     = !contains([for r in google_project_iam_member.deploy : r.role], "roles/storage.admin")
    error_message = "Deploy SA must not have project-wide roles/storage.admin"
  }

  assert {
    condition     = !contains([for r in google_project_iam_member.deploy : r.role], "roles/editor")
    error_message = "Deploy SA must not have roles/editor"
  }

  assert {
    condition     = !contains([for r in google_project_iam_member.deploy : r.role], "roles/owner")
    error_message = "Deploy SA must not have roles/owner"
  }

  assert {
    condition     = contains([for r in google_project_iam_member.deploy : r.role], "roles/artifactregistry.writer")
    error_message = "Deploy SA must be able to push images to Artifact Registry"
  }
}

run "deploy_sa_gets_scoped_state_bucket_access_instead" {
  command = plan

  assert {
    condition     = google_storage_bucket_iam_member.deploy_state_bucket.role == "roles/storage.objectAdmin"
    error_message = "Deploy SA should get roles/storage.objectAdmin scoped to the state bucket, not a project-wide role"
  }

  assert {
    condition     = google_storage_bucket_iam_member.deploy_state_bucket.bucket == google_storage_bucket.terraform_state.name
    error_message = "The scoped IAM binding must target the Terraform state bucket"
  }
}

run "state_bucket_has_versioning_and_lifecycle_cleanup" {
  command = plan

  assert {
    condition     = google_storage_bucket.terraform_state.versioning[0].enabled == true
    error_message = "State bucket must have versioning enabled"
  }

  assert {
    condition     = length(google_storage_bucket.terraform_state.lifecycle_rule) == 1
    error_message = "State bucket should have a lifecycle rule to expire old noncurrent versions"
  }

  assert {
    condition     = anytrue([for a in google_storage_bucket.terraform_state.lifecycle_rule[0].action : a.type == "Delete"])
    error_message = "Lifecycle rule should delete old noncurrent versions"
  }
}

run "budget_alerts_use_expected_defaults" {
  command = plan

  assert {
    condition     = google_billing_budget.project_budget.amount[0].specified_amount[0].units == "200"
    error_message = "Default monthly budget amount should be 200 SEK"
  }

  assert {
    condition     = google_billing_budget.project_budget.amount[0].specified_amount[0].currency_code == "SEK"
    error_message = "Default monthly budget currency should be SEK"
  }

  assert {
    condition     = length(google_billing_budget.project_budget.threshold_rules) == 4
    error_message = "Expected 4 default budget alert thresholds (50/70/90/100)"
  }

  assert {
    condition     = anytrue([for t in google_billing_budget.project_budget.threshold_rules : t.threshold_percent == 1])
    error_message = "Budget should alert at 100% threshold"
  }

  assert {
    condition     = length(google_monitoring_notification_channel.budget_email) == 1
    error_message = "Expected exactly one email notification channel for the default budget_alert_emails"
  }

  assert {
    condition     = google_monitoring_notification_channel.budget_email["gcp@kaktus.nu"].labels["email_address"] == "gcp@kaktus.nu"
    error_message = "Notification channel must target the configured alert email"
  }

  assert {
    condition     = contains(google_billing_budget.project_budget.budget_filter[0].projects, "projects/123456789012")
    error_message = "budget_filter.projects must use the numeric project number, not the project ID string"
  }

  assert {
    condition     = google_billing_budget.project_budget.budget_filter[0].calendar_period == "MONTH"
    error_message = "budget_filter.calendar_period must be explicitly set to MONTH (API requires calendar_period or custom_period, no silent default)"
  }
}

run "budget_rejects_non_positive_amount" {
  command = plan

  variables {
    monthly_budget_amount = 0
  }

  expect_failures = [
    var.monthly_budget_amount,
  ]
}
