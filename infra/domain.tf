# Custom domain for the Cloud Run service, via Cloud Run's built-in domain
# mapping (Preview - not GA, but no standing cost and simple, appropriate
# for this project's cost-minimizing MVP scope). Google auto-provisions the
# managed TLS certificate once the DNS record below is in place.
#
# Manual prerequisite: verify domain ownership with Google BEFORE applying
# this resource, e.g.:
#   gcloud domains verify baby.kaktus.nu
# (or via https://search.google.com/search-console, tied to the same
# Google identity used for `gcloud auth login` / application-default creds)
# Domain mapping creation fails until ownership is verified.
#
# After a real apply, read the `domain_mapping_dns_records` output and add
# the listed record(s) at your DNS provider (typically a CNAME for a
# subdomain like baby.kaktus.nu -> ghs.googlehosted.com, but use the
# apply-time output as the source of truth).
resource "google_cloud_run_domain_mapping" "babytabs" {
  name     = var.custom_domain
  location = var.region

  metadata {
    namespace = var.project_id
  }

  spec {
    route_name = google_cloud_run_v2_service.babytabs.name
  }
}
