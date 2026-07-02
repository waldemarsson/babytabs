output "service_url" {
  description = "Public URL of the BabyTabs Cloud Run service (default *.run.app URL)."
  value       = google_cloud_run_v2_service.babytabs.uri
}

output "custom_domain" {
  description = "Custom domain mapped to the Cloud Run service."
  value       = google_cloud_run_domain_mapping.babytabs.name
}

output "domain_mapping_dns_records" {
  description = "DNS records to create at your DNS provider to complete the custom domain mapping (populated after a real apply)."
  value       = google_cloud_run_domain_mapping.babytabs.status
}
