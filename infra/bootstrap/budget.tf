# Budget alerting for the project. The billing budget itself is a
# billing-account-scoped resource (not project-scoped), so it needs
# `var.billing_account` and the identity applying this module must have
# `roles/billing.admin` (or equivalent) on that billing account.
#
# budget_filter.projects requires the numeric project *number*, not the
# project ID string, hence the data source lookup below.
data "google_project" "current" {
  project_id = var.project_id
}

resource "google_monitoring_notification_channel" "budget_email" {
  for_each = toset(var.budget_alert_emails)

  project      = var.project_id
  display_name = "Budget alert email: ${each.value}"
  type         = "email"

  labels = {
    email_address = each.value
  }

  depends_on = [
    google_project_service.required["monitoring.googleapis.com"],
  ]
}

resource "google_billing_budget" "project_budget" {
  billing_account = var.billing_account
  display_name    = "babytabs monthly budget"

  budget_filter {
    projects        = ["projects/${data.google_project.current.number}"]
    calendar_period = "MONTH"
  }

  amount {
    specified_amount {
      currency_code = var.monthly_budget_currency
      units         = tostring(var.monthly_budget_amount)
    }
  }

  dynamic "threshold_rules" {
    for_each = var.budget_alert_thresholds
    content {
      threshold_percent = threshold_rules.value / 100
      spend_basis       = "CURRENT_SPEND"
    }
  }

  all_updates_rule {
    monitoring_notification_channels = [
      for c in google_monitoring_notification_channel.budget_email : c.id
    ]
    disable_default_iam_recipients = false
  }

  depends_on = [
    google_project_service.required["billingbudgets.googleapis.com"],
    google_project_service.required["cloudbilling.googleapis.com"],
  ]
}
