# OpenTofu configuration for ksio2124.com — complete inventory.
#
# This models ALL existing DNS records in Cloudflare for the zone.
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
# A records (all proxied=false, ttl=1, value=157.131.126.2)
# ---------------------------------------------------------------------------
resource "cloudflare_record" "apex_a" {
  zone_id = data.cloudflare_zone.ksio2124.id
  name    = "@"
  type    = "A"
  value   = var.vm_ipv4
  ttl     = 1
  proxied = false
}

resource "cloudflare_record" "anki_sync_server_a" {
  zone_id = data.cloudflare_zone.ksio2124.id
  name    = "anki-sync-server"
  type    = "A"
  value   = var.vm_ipv4
  ttl     = 1
  proxied = false
}

resource "cloudflare_record" "headscale_a" {
  zone_id = data.cloudflare_zone.ksio2124.id
  name    = "headscale"
  type    = "A"
  value   = var.vm_ipv4
  ttl     = 1
  proxied = false
}

resource "cloudflare_record" "immich_a" {
  zone_id = data.cloudflare_zone.ksio2124.id
  name    = "immich"
  type    = "A"
  value   = var.vm_ipv4
  ttl     = 1
  proxied = false
}

resource "cloudflare_record" "mail_a" {
  zone_id = data.cloudflare_zone.ksio2124.id
  name    = "mail"
  type    = "A"
  value   = var.vm_ipv4
  ttl     = 1
  proxied = false
}

resource "cloudflare_record" "mqtt_a" {
  zone_id = data.cloudflare_zone.ksio2124.id
  name    = "mqtt"
  type    = "A"
  value   = var.vm_ipv4
  ttl     = 1
  proxied = false
}

resource "cloudflare_record" "nextcloud_a" {
  zone_id = data.cloudflare_zone.ksio2124.id
  name    = "nextcloud"
  type    = "A"
  value   = var.vm_ipv4
  ttl     = 1
  proxied = false
}

resource "cloudflare_record" "onlyoffice_a" {
  zone_id = data.cloudflare_zone.ksio2124.id
  name    = "onlyoffice"
  type    = "A"
  value   = var.vm_ipv4
  ttl     = 1
  proxied = false
}

resource "cloudflare_record" "s3_api_a" {
  zone_id = data.cloudflare_zone.ksio2124.id
  name    = "s3-api"
  type    = "A"
  value   = var.vm_ipv4
  ttl     = 1
  proxied = false
}

resource "cloudflare_record" "s3_web_wildcard_a" {
  zone_id = data.cloudflare_zone.ksio2124.id
  name    = "*.s3-web"
  type    = "A"
  value   = var.vm_ipv4
  ttl     = 1
  proxied = false
}

resource "cloudflare_record" "s3_web_a" {
  zone_id = data.cloudflare_zone.ksio2124.id
  name    = "s3-web"
  type    = "A"
  value   = var.vm_ipv4
  ttl     = 1
  proxied = false
}

resource "cloudflare_record" "wordpress_a" {
  zone_id = data.cloudflare_zone.ksio2124.id
  name    = "wordpress"
  type    = "A"
  value   = var.vm_ipv4
  ttl     = 1
  proxied = false
}

# ---------------------------------------------------------------------------
# AAAA records (all proxied=false, ttl=1)
# ---------------------------------------------------------------------------
resource "cloudflare_record" "anki_sync_server_aaaa" {
  zone_id = data.cloudflare_zone.ksio2124.id
  name    = "anki-sync-server"
  type    = "AAAA"
  value   = "2001:5a8:4a4d:5b02:9c3e:5b7d:9cd7:d7ea"
  ttl     = 1
  proxied = false
}

resource "cloudflare_record" "garage_aaaa" {
  zone_id = data.cloudflare_zone.ksio2124.id
  name    = "garage"
  type    = "AAAA"
  value   = "2001:5a8:4a73:1402:a004:f024:b222:9555"
  ttl     = 1
  proxied = false
}

resource "cloudflare_record" "headscale_aaaa" {
  zone_id = data.cloudflare_zone.ksio2124.id
  name    = "headscale"
  type    = "AAAA"
  value   = "2001:5a8:657:31::16:cd74"
  ttl     = 1
  proxied = false
}

resource "cloudflare_record" "immich_aaaa" {
  zone_id = data.cloudflare_zone.ksio2124.id
  name    = "immich"
  type    = "AAAA"
  value   = "2001:5a8:4a4d:5b02:44f8:fdff:fee7:e5e"
  ttl     = 1
  proxied = false
}

resource "cloudflare_record" "apex_aaaa" {
  zone_id = data.cloudflare_zone.ksio2124.id
  name    = "@"
  type    = "AAAA"
  value   = "2001:5a8:657:31::16:cd74"
  ttl     = 1
  proxied = false
}

resource "cloudflare_record" "mail_aaaa" {
  zone_id = data.cloudflare_zone.ksio2124.id
  name    = "mail"
  type    = "AAAA"
  value   = "2001:5a8:657:31::10:3729"
  ttl     = 1
  proxied = false
}

resource "cloudflare_record" "mqtt_aaaa" {
  zone_id = data.cloudflare_zone.ksio2124.id
  name    = "mqtt"
  type    = "AAAA"
  value   = "2001:5a8:4a4d:5b02:54e7:3d2:7723:ccac"
  ttl     = 1
  proxied = false
}

resource "cloudflare_record" "nextcloud_aaaa" {
  zone_id = data.cloudflare_zone.ksio2124.id
  name    = "nextcloud"
  type    = "AAAA"
  value   = "2001:5a8:4a4d:5b02:5386:d98a:cd40:3b0"
  ttl     = 1
  proxied = false
}

resource "cloudflare_record" "onlyoffice_aaaa" {
  zone_id = data.cloudflare_zone.ksio2124.id
  name    = "onlyoffice"
  type    = "AAAA"
  value   = "2001:5a8:4a4d:5b02:337e:f8d7:552a:3fbb"
  ttl     = 1
  proxied = false
}

resource "cloudflare_record" "rsync_aaaa" {
  zone_id = data.cloudflare_zone.ksio2124.id
  name    = "rsync"
  type    = "AAAA"
  value   = "2001:5a8:4a7c:ac02:9b8a:ea7d:9bb4:1642"
  ttl     = 1
  proxied = false
}

resource "cloudflare_record" "s3_api_aaaa" {
  zone_id = data.cloudflare_zone.ksio2124.id
  name    = "s3-api"
  type    = "AAAA"
  value   = "2001:5a8:657:31::16:cd74"
  ttl     = 1
  proxied = false
}

resource "cloudflare_record" "s3_web_wildcard_aaaa" {
  zone_id = data.cloudflare_zone.ksio2124.id
  name    = "*.s3-web"
  type    = "AAAA"
  value   = "2001:5a8:657:31::16:cd74"
  ttl     = 1
  proxied = false
}

resource "cloudflare_record" "s3_web_aaaa" {
  zone_id = data.cloudflare_zone.ksio2124.id
  name    = "s3-web"
  type    = "AAAA"
  value   = "2001:5a8:657:31::16:cd74"
  ttl     = 1
  proxied = false
}

resource "cloudflare_record" "testing_aaaa" {
  zone_id = data.cloudflare_zone.ksio2124.id
  name    = "testing"
  type    = "AAAA"
  value   = "2001:5a8:4a57:4b02:48a:4da9:fb54:901a"
  ttl     = 1
  proxied = false
}

resource "cloudflare_record" "wordpress_aaaa" {
  zone_id = data.cloudflare_zone.ksio2124.id
  name    = "wordpress"
  type    = "AAAA"
  value   = "2001:5a8:657:31::16:cd74"
  ttl     = 1
  proxied = false
}

# ---------------------------------------------------------------------------
# CNAME records (all proxied=false, ttl=1)
# ---------------------------------------------------------------------------
resource "cloudflare_record" "mt16_cname" {
  zone_id = data.cloudflare_zone.ksio2124.id
  name    = "mt16"
  type    = "CNAME"
  value   = "smtp.mailtrap.live"
  ttl     = 1
  proxied = false
}

resource "cloudflare_record" "mt_link_cname" {
  zone_id = data.cloudflare_zone.ksio2124.id
  name    = "mt-link"
  type    = "CNAME"
  value   = "t.mailtrap.live"
  ttl     = 1
  proxied = false
}

resource "cloudflare_record" "rwmt1_domainkey_cname" {
  zone_id = data.cloudflare_zone.ksio2124.id
  name    = "rwmt1._domainkey"
  type    = "CNAME"
  value   = "rwmt1.dkim.smtp.mailtrap.live"
  ttl     = 1
  proxied = false
}

resource "cloudflare_record" "rwmt2_domainkey_cname" {
  zone_id = data.cloudflare_zone.ksio2124.id
  name    = "rwmt2._domainkey"
  type    = "CNAME"
  value   = "rwmt2.dkim.smtp.mailtrap.live"
  ttl     = 1
  proxied = false
}

# ---------------------------------------------------------------------------
# MX record (email)
# ---------------------------------------------------------------------------
resource "cloudflare_record" "mx" {
  zone_id  = data.cloudflare_zone.ksio2124.id
  name     = "@"
  type     = "MX"
  value    = "mail.ksio2124.com"
  priority = 10
  ttl      = 1
  proxied  = false
}

# ---------------------------------------------------------------------------
# TXT records (email / security)
# ---------------------------------------------------------------------------
resource "cloudflare_record" "acme_challenge_nextcloud_txt" {
  zone_id = data.cloudflare_zone.ksio2124.id
  name    = "_acme-challenge.nextcloud"
  type    = "TXT"
  value   = "lDoUxN-8ymBXn6Gs9kE9wO8gBA9oV93VeCcOqwwvsjw"
  ttl     = 120
  proxied = false
}

resource "cloudflare_record" "dmarc_txt" {
  zone_id = data.cloudflare_zone.ksio2124.id
  name    = "_dmarc"
  type    = "TXT"
  value   = "v=DMARC1; p=none;"
  ttl     = 1
  proxied = false
}

resource "cloudflare_record" "spf_txt" {
  zone_id = data.cloudflare_zone.ksio2124.id
  name    = "@"
  type    = "TXT"
  value   = "v=spf1 mx -all"
  ttl     = 1
  proxied = false
}

resource "cloudflare_record" "dkim_txt" {
  zone_id = data.cloudflare_zone.ksio2124.id
  name    = "mail._domainkey"
  type    = "TXT"
  value   = "v=DKIM1; k=rsa; p=MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAtOIq0BuAZ4o76aXrBm7aWBDEPDlmSit83pFGcnvOvzCPInTfKK38/u8bSRrs3Tj1RhMMMGmk3Sobg9c2K5V+DaaIovY48jTdWRCRTFk9cc3hr55BdOUv6uQ3jDnCRo8M8VUCDsClAtQgUlXBr3PYFwx6EnhdQBmG0aJ9R4qNBPHW0UwrV0xN7xKt4Gx2hCKblCAM4eeTKhUOP9HlsIuviVvWusPph6bkdEQnTx0ujMV2BhOGDs0xjDXyCTmst/1C5rDqKO9yDPFjWmiIZCMmon31c7YoI53uezmcRV06LktWWv9FxjcsVXQER6eVzs+b/1GeO9ZNE+Q6jqoLi0gZXQIDAQAB"
  ttl     = 1
  proxied = false
}
