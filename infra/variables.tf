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

variable "db_connection_string" {
  description = "Neon PostgreSQL connection string, supplied out-of-band."
  type        = string
  sensitive   = true
}
