output "workload_identity_provider" {
  description = "Full resource name of the GitHub workload identity provider."
  value       = google_iam_workload_identity_pool_provider.github.name
}

output "deploy_service_account_email" {
  description = "Email of the deploy service account used by CD."
  value       = google_service_account.deploy.email
}

output "state_bucket_name" {
  description = "Terraform state bucket name."
  value       = google_storage_bucket.terraform_state.name
}

output "artifact_registry_repository" {
  description = "Artifact Registry repository id."
  value       = google_artifact_registry_repository.babytabs.repository_id
}

output "budget_name" {
  description = "Resource name of the project budget alert."
  value       = google_billing_budget.project_budget.name
}
