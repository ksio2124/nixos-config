# Variables for Cloudflare OpenTofu configuration

variable "cloudflare_api_token" {
  type        = string
  description = "Cloudflare API token with DNS:Edit and Zone:Read permissions for ksio2124.com"
  sensitive   = true
  # Set via TF_VAR_cloudflare_api_token env var (never hardcode)
}

variable "zone_name" {
  type        = string
  default     = "ksio2124.com"
  description = "Cloudflare zone to manage"
}

variable "vm_ipv4" {
  type        = string
  description = "Public IPv4 address of the ingress VM (the one receiving traffic)"
}

variable "proxied" {
  type        = bool
  default     = true
  description = "Enable Cloudflare proxy (orange cloud) for apex + wildcard records"
}