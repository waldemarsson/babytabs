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

variable "billing_account" {
  description = "GCP Billing Account ID (format XXXXXX-XXXXXX-XXXXXX) that the project is linked to. Required for the budget alert; no default since it is account-specific and not safe to guess."
  type        = string
}

variable "monthly_budget_amount" {
  description = "Monthly spend budget for the project, in monthly_budget_currency, used for budget alerting."
  type        = number
  default     = 200

  validation {
    condition     = var.monthly_budget_amount > 0
    error_message = "monthly_budget_amount must be a positive number."
  }
}

variable "monthly_budget_currency" {
  description = "ISO 4217 currency code for monthly_budget_amount."
  type        = string
  default     = "SEK"
}

variable "budget_alert_thresholds" {
  description = "Percentages (0-100) of monthly_budget_amount at which to send a budget alert."
  type        = list(number)
  default     = [50, 70, 90, 100]

  validation {
    condition     = alltrue([for t in var.budget_alert_thresholds : t > 0])
    error_message = "budget_alert_thresholds values must all be greater than 0."
  }
}

variable "budget_alert_emails" {
  description = "Email addresses to notify via Cloud Monitoring notification channels when a budget threshold is crossed."
  type        = list(string)
  default     = ["gcp@kaktus.nu"]

  validation {
    condition     = length(var.budget_alert_emails) > 0
    error_message = "At least one budget_alert_emails address is required."
  }
}
