variable "project_id" {
  description = "GCP project id for runtime resources."
  type        = string
}

variable "region" {
  description = "Default region for regional runtime resources."
  type        = string
  default     = "europe-north1"
}

variable "image" {
  description = "Full Artifact Registry image reference for the Cloud Run service. Empty uses the module default path."
  type        = string
  default     = ""
}

variable "custom_domain" {
  description = "Custom domain mapped to the Cloud Run service. Must be verified with Google (gcloud domains verify) before apply."
  type        = string
  default     = "baby.kaktus.nu"
}
