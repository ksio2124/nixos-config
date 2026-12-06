# OpenTofu Cloudflare DNS Consolidation Plan
# Review by Antigravity ACP agent

## Architecture Overview
Single-ingress design for ksio2124.com:
- One apex A record → ingress VM public IPv4
- One wildcard CNAME (*.ksio2124.com → ksio2124.com)
- Single nginx on ingress VM handles all subdomains by Host header / SNI
- Cloudflare edge terminates TLS (Full/Origin-Cert) if proxied = true

## OpenTofu Module Files Created

### modules/services/cloudflare/main.tf
- Provider "cloudflare"
- data "cloudflare_zone" "ksio2124" for zone lookup
- resource "cloudflare_record" "apex_a": A record at "@" pointing to var.vm_ipv4
- resource "cloudflare_record" "wildcard": CNAME "*" → var.zone_name
- All commented-out legacy mail records intentionally excluded

### modules/services/cloudflare/variables.tf
- cloudflare_api_token: sensitive, set via TF_VAR_ env from sops-decrypted secret
- zone_name: default "ksio2124.com"
- vm_ipv4: required - user provides the public IPv4 of the ingress host
- proxied: bool, default true (orange cloud = Cloudflare terminates TLS)
- outputs: zone_id, zone_name, apex_record_fqdn, wildcard_record_fqdn

### modules/services/cloudflare/.gitignore
- *.tfstate, *.tfstate.*, .terraform/, .terraform.lock.hcl, *.tfplan, *.tfvars, crash.log

### modules/services/cloudflare/README.md
- Setup: add token to sops config.yaml → uncomment sops.secrets in home.nix → rebuild
- Run: source scripts/tf-opentofu.sh && tofu init → tofu plan → tofu apply
- Caveats: VM behind NAT, wildcard cert path, email records separate, DDNS conflict

## Host Configuration Changes

### modules/hosts/openclawvm/configuration.nix
- opentofu installed (free MPL 2.0 — no unfree predicate needed)
- Only antigravity-cli remains in the allowUnfreePredicate (unchanged)
- environment.systemPackages includes opentofu

### modules/hosts/openclawvm/home.nix
- sops.secrets."cloudflare/api_token" declared (commented until user adds key)
- After user adds cloudflare api_token to modules/hosts/openclawvm/secrets/config.yaml and rebuilds,
  the decrypted token appears at ~/.config/sops-nix/secrets/cloudflare/api_token

### scripts/tf-opentofu.sh
- Wrapper: exports TF_VAR_cloudflare_api_token from ~/.config/sops-nix/secrets/cloudflare/api_token
- Falls back to env var if sops secret missing
- Runs `exec "$@"` so `source scripts/tf-opentofu.sh && tofu plan` works

## DNS Design Decisions

| Record | Type | Value | Proxied? | Notes |
|---|---|---|---|---|
| ksio2124.com | A | <vm-ip> | yes (recommended) | apex |
| *.ksio2124.com | CNAME | ksio2124.com | yes | all subdomains |
| MX, TXT, SPF, DKIM, DMARC | — | — | — | intentionally left OUT (mail on themis) |

## TLS Termination Paths

### Path A: Cloudflare proxy + Origin Certificate (recommended)
- proxied = true (orange cloud)
- Cloudflare edge terminates HTTPS with auto-generated 15-year Origin cert
- Origin nginx config uses HTTP (port 80) — Cloudflare→origin is plaintext but trusted
- No ACME/Let's Encrypt needed. Simplest ops.
- Downside: users see Cloudflare's green padlock, not their own cert chain

### Path B: Let's Encrypt wildcard via ACME DNS-01
- proxied = true or false (but need cert on origin)
- Configure security.acme in NixOS with dnsProvider = "cloudflare"
- nginx handles TLS with certbot-managed cert
- More ops (renewal), but users see their own CA cert
- Downside: renewal chore, nginx config complexity

### Path C: Custom uploaded cert + DNS-only (proxied = false)
- Upload your own cert to Cloudflare
- DNS-only, origin terminates TLS with your cert
- nginx handles full TLS
- Middle ground but requires cert management

## Migration Path from Current Setup

### Before applying OpenTofu:
1. Confirm public IPv4 for apex A record (currently 157.131.126.2 egress, but needs port-forward)
2. Decide proxy mode: proxied=true (cloudflare Origin Cert) or proxied=false (you manage TLS)
3. Add Cloudflare API token to sops config (encrypted)
4. Uncomment sops.secrets."cloudflare/api_token" in home.nix, rebuild host + home-manager
5. Run tofu init → tofu import (zone data already in Cloudflare, we import into state) → tofu plan

### After apply:
- DNS: apex + wildcard now managed by OpenTofu state
- nginx on ingress VM: single config routing by Host header
- Remove or keep cloudflare-ddns on themis: MUST decide. If kept, A/AAAA records will conflict with static Terraform/OpenTofu records. Recommend removing DDNS now that everything flows through one ingress.

## Risks & Mitigations

| Risk | Mitigation |
|---|---|
| VM egress IP is shared NAT, not inbound-reachable | Port-forward on host/router, or move ingress to themis (has public IP) |
| DDNS on themis rewrites same records | Remove DDNS now; all records in single state |
| Wildcard CNAME loop if nginx misconfigured | Validate nginx config `server_name *.ksio2124.com;` and do `tofu apply -target=cloudflare_record.wildcard` incrementally |
| Token exposure in env / process list | Wrapper reads from sops-decrypted file only; never hardcode |
| Accidental import of existing records causing "already exists" | First run `tofu plan` to preview; use `-target` to import one at a time if needed |

## Action Items Before Running tofu

- [ ] Confirm vm_ipv4 value (public IP, or decide on themis instead)
- [ ] Choose proxied: true (cloudflare Origin Cert) or false
- [ ] Add Cloudflare API token to modules/hosts/openclawvm/secrets/config.yaml
- [ ] Uncomment sops.secrets."cloudflare/api_token" in home.nix
- [ ] Rebuild: sudo nixos-rebuild switch --flake .#openclawvm + home-manager
- [ ] Source wrapper: source scripts/tf-opentofu.sh && tofu init
- [ ] Inspect: tofu plan (preview all changes)
- [ ] Apply: tofu apply (commit DNS to state)

## Antigravity Review Checklist

Please verify the following independently:

1. OpenTofu HCL syntax correctness (no provider download needed for fmt check)
2. Variable declarations match usage in main.tf
3. Gitignore excludes appropriate files
4. Nix config changes are minimal and correct (opentofu install, sops secret declared)
5. Wrapper script correctly sources from sops path without exposing secrets
6. DDNS conflict handling is properly addressed (or flagged as blocker)
7. TLS termination path chosen and consistent throughout (proxied flag, cert approach)
8. Mail records intentionally excluded and documented
9. Import strategy: before-first-apply plan is safe (no "already exists" errors)
10. Overall architecture: single-ingress model correctly implements user's "one nginx, one apex, all subdomains via CNAME" ask

Return a concise review report with any blockers, corrections, or approvals.