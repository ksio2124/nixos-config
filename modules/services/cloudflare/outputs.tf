# Cloudflare OpenTofu outputs

output "zone_id" {
  description = "Cloudflare zone ID for ksio2124.com"
  value       = data.cloudflare_zone.ksio2124.id
  sensitive   = true
}

output "zone_name" {
  description = "Managed zone name"
  value       = data.cloudflare_zone.ksio2124.name
}

output "apex_record_fqdn" {
  description = "Fully-qualified name of apex A record"
  value       = "ksio2124.com"
}

output "wildcard_record_fqdn" {
  description = "Fully-qualified name of wildcard CNAME record"
  value       = "*.ksio2124.com"
}