variable "project_id" {
  description = "GCP project id for bootstrap resources."
  type        = string
}

variable "region" {
  description = "Default region for regional resources."
  type        = string
  default     = "europe-north1"
}

variable "github_repository" {
  description = "GitHub owner/repository allowed to federate."
  type        = string
  default     = "waldemarsson/babytabs"
}
