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

variable "db_tier" {
  description = "Cloud SQL machine tier to use for the PostgreSQL instance."
  type        = string
  default     = "db-f1-micro"
}

variable "db_deletion_protection" {
  description = "Whether Terraform should enable Cloud SQL deletion protection."
  type        = bool
  default     = false
}
