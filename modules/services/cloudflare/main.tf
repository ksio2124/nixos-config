# OpenTofu configuration for ksio2124.com — single-ingress model.
#
# Design: one apex A record points at the ingress VM; a wildcard CNAME makes
# every subdomain resolve to the apex. A single nginx on that VM terminates
# TLS (via Cloudflare Origin Certificate if proxied=true, or your own ACME
# wildcard cert if proxied=false) and routes by Host/SNI to backends.
#
# Source of truth: this repository. Run `tofu` from this directory.

terraform {
  required_version = ">= 1.6"
  required_providers {
    cloudflare = {
      source  = "cloudflare/cloudflare"
      version = "~> 4.0"
    }
  }
}

provider "cloudflare" {
  api_token = var.cloudflare_api_token
}

data "cloudflare_zone" "ksio2124" {
  name = var.zone_name
}

# ---------------------------------------------------------------------------
# Single A record for the apex -> ingress VM public IPv4
# ---------------------------------------------------------------------------
resource "cloudflare_record" "apex_a" {
  zone_id = data.cloudflare_zone.ksio2124.id
  name    = "@"
  type    = "A"
  value   = var.vm_ipv4
  ttl     = 1 # 1 = automatic
  proxied = var.proxied
}

# ---------------------------------------------------------------------------
# Wildcard: every subdomain resolves to the apex (single nginx handles routing)
# ---------------------------------------------------------------------------
resource "cloudflare_record" "wildcard" {
  zone_id = data.cloudflare_zone.ksio2124.id
  name    = "*"
  type    = "CNAME"
  value   = var.zone_name
  ttl     = 1
  proxied = var.proxied
}

# ---------------------------------------------------------------------------
# Email records are intentionally LEFT OUT of this "one record" model.
# Mail (MX/TXT/SPF/DKIM/DMARC) is still served by the mail host and must be
# managed separately (see commented examples in git history / themis config).
# Uncomment if you migrate mail onto this ingress VM too.
# ---------------------------------------------------------------------------
# resource "cloudflare_record" "mx" {
#   zone_id  = data.cloudflare_zone.ksio2124.id
#   name     = "@"
#   type     = "MX"
#   value    = "mail.ksio2124.com"
#   priority = 10
#   ttl      = 3600
#   proxied  = false
# }
