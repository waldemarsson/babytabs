provider "google" {
  project = var.project_id
  region  = var.region

  # Explicitly force the quota/billing project for API calls (some APIs,
  # e.g. billingbudgets.googleapis.com, don't reliably honor the ADC
  # quota_project_id and fall back to gcloud's own default OAuth client
  # project instead).
  user_project_override = true
  billing_project       = var.project_id
}
