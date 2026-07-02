output "service_url" {
  description = "Public URL of the BabyTabs Cloud Run service."
  value       = google_cloud_run_v2_service.babytabs.uri
}
