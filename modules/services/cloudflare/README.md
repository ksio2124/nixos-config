# Cloudflare DNS via OpenTofu — single-ingress model

This module manages `ksio2124.com` DNS records using OpenTofu (free, MPL 2.0).
It follows a **single-ingress** design:

- **One A record** for the apex `ksio2124.com` → ingress VM public IPv4.
- **One wildcard CNAME** `*.ksio2124.com` → `ksio2124.com`.
- A **single nginx** on that VM terminates TLS and reverse-proxies by Host/SNI.

## Files

| File | Purpose |
|---|---|
| `main.tf` | Provider, zone lookup, apex A + wildcard CNAME records |
| `variables.tf` | `cloudflare_api_token`, `zone_name`, `vm_ipv4`, `proxied` |
| `.gitignore` | State/plan files excluded from git |

## Setup

### 1. Add the Cloudflare API token (sops-nix, encrypted)

```bash
cd /home/vm/nixos-config
nix run nixpkgs#sops edit modules/hosts/openclawvm/secrets/config.yaml
```

Add:

```yaml
cloudflare:
    api_token: <token>
```

Then uncomment in `modules/hosts/openclawvm/home.nix`:

```nix
sops.secrets."cloudflare/api_token" = {};
```

Rebuild (`sudo nixos-rebuild switch` + home-manager) so the token is decrypted to
`~/.config/sops-nix/secrets/cloudflare/api_token`.

### 2. Run OpenTofu

```bash
cd /home/vm/nixos-config/main/modules/services/cloudflare
source /home/vm/nixos-config/main/scripts/tf-opentofu.sh tofu init
source /home/vm/nixos-config/main/scripts/tf-opentofu.sh tofu plan    # preview
source /home/vm/nixos-config/main/scripts/tf-opentofu.sh tofu apply   # apply
```

## Caveats

- **VM is behind NAT** — the A record must point at a public IPv4 that forwards
  80/443 to the ingress VM (port-forward on the host/router). The VM's Tailscale
  IP (`100.64.0.6`) is not publicly routable.
- **Wildcard cert + ACME** — a single nginx serving `*.ksio2124.com` needs a
  wildcard TLS cert, which requires **DNS-01** validation (Cloudflare), not
  HTTP-01. Configure `security.acme` with `dnsProvider = "cloudflare"` and the
  token.
- **Email is separate** — MX/TXT/SPF/DKIM/DMARC are intentionally not in this
  "one record" model. Keep them on the mail host unless you migrate mail too.
- **DDNS** — if your public IP is dynamic, the static A record will go stale.
  Either keep `cloudflare-ddns` or use a dynamic IP data source in Terraform.