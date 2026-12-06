# Immich Single-Ingress Staged Cutover & Rollback Runbook

Target service: `immich.ksio2124.com` on `themis` (`nixosConfigurations.themis`).
Desired end state: public `immich.ksio2124.com` is a `CNAME` to apex `ksio2124.com` (dual-stack `A` + `AAAA`), per-service DDNS for Immich is eliminated while `themis` maintains the apex `ksio2124.com` DDNS updater, host `nginx` terminates TLS and proxies directly to `http://[fdcf:4b47:cf30::13]:2283`, and container-local `nginx`/ACME fallback is retired after drain.

## Current Baseline (Stage 1 Deployed — PR #11 / `themis` Generation 709)

Implemented in `origin/main` (`acb8b66`) and active on `themis`:

- **Host reverse proxy (`modules/hosts/themis/server.nix`)**: `nginx` terminates TLS for `immich.ksio2124.com` using `useACMEHost = "ipv4-container-proxies"` (DNS-01 with `dnsResolver = "1.1.1.1:53"`) and proxies directly to `http://[fdcf:4b47:cf30::13]:2283` over `br-isolated`. Host `nginx` binds both `0.0.0.0:{80,443}` and `[::0]:{80,443}`.
- **Host firewall (`modules/hosts/themis/firewall.nix`)**: `wan` allows TCP `80` and `443` in `inet nixos-fw` (IPv4 and IPv6).
- **Split-horizon DNS (`modules/hosts/themis/router.nix`)**: `unbound` keeps `"immich.ksio2124.com." transparent` and serves local `A 192.168.1.1` and `AAAA fdcf:4b47:cf30::1` to LAN clients.
- **Container DDNS removed (`modules/services/immich.nix`)**: `services.cloudflare-ddns` and its credential load are removed from `containers.immich`.
- **Intentional Stage 1 protections retained**:
  - `services.cloudflare-ddns.ip4Domains` on `themis` still includes `"immich.ksio2124.com"` while a public `A` record exists.
  - `containers.immich` still runs `nginx` (ports `80`/`443`) and `security.acme` for public IPv6 clients until DNS cutover and drain are verified.
- **Automated regression check (`modules/checks/immich-single-ingress.nix`)**: enforces Stage 1 / pre-cutover invariants via `checks.x86_64-linux.immich-single-ingress`.

## Known Blockers Before Executing Stage 2 DNS Cutover

Verify and resolve all of these before modifying live Cloudflare DNS or removing `"immich.ksio2124.com"` from `ip4Domains`:

1. **Apex `cloudflare-ddns` token failure on `themis`**:
   - Observed on `themis` gen 709: `cloudflare-ddns.service` fails with `Invalid access token (9109)` and `exceeded available rate limit retries` across all configured records (including apex `ksio2124.com`).
   - Do not switch `immich.ksio2124.com` to `CNAME -> ksio2124.com` and drop per-service DDNS until `themis`'s `sops.secrets."cloudflare-ddns/credentials"` token is repaired and `cloudflare-ddns.service` updates `ksio2124.com` cleanly without errors.
2. **Unmerged OpenTofu DNS inventory reconciliation**:
   - The Cloudflare OpenTofu inventory lives on unmerged branch `openclaw-vm-tls-and-model` in `/home/vm/nixos-config/main/modules/services/cloudflare/` (where `main.tf` currently models separate `immich_a` and `immich_aaaa` records).
   - Coordinate Cloudflare DNS changes with OpenTofu state/config so `tofu apply` does not revert `immich.ksio2124.com` back to `A`/`AAAA` records.
3. **Off-LAN external IPv6 validation**:
   - On-host checks confirm `themis` host `nginx` serves verified TLS over `wan` IPv6 (`[2001:5a8:657:31::16:cd74]:443` -> HTTP/2 `200`) and external IPv6 scanners reach other vhosts on `themis`, while container `nginx` still receives external IPv6 hits (`2001:5a8:4a4d:5b02:44f8:fdff:fee7:e5e`). Confirm off-LAN IPv6 client access works through `themis` WAN IPv6 immediately after cutover before ever scheduling Stage 3 cleanup.

## Stage 2: Coordinated DNS Cutover + Per-Service DDNS Removal

**Ordering invariant:** Never remove `"immich.ksio2124.com"` from `services.cloudflare-ddns.ip4Domains` before the Cloudflare `immich` `A` record is replaced by the `CNAME` to `ksio2124.com`.

### Pre-cutover checks

1. Repair/verify `themis` `cloudflare-ddns` API token (out-of-band via `sops` on `modules/hosts/themis/secrets/config.yaml`) and confirm `journalctl -u cloudflare-ddns` reports healthy apex `ksio2124.com` A and AAAA checks.
2. Confirm `acme-order-renew-ipv4-container-proxies.service` certificate covers `immich.ksio2124.com` and is valid.
3. Run the read-only verifier:
   ```sh
   bash scripts/verify-immich-single-ingress.sh --stage pre-cutover
   ```
   (Add `--ssh root@192.168.76.1 --ssh-opts "..."` when running from `openclawvm`.)

### Cutover sequence

1. **Update Cloudflare DNS (and OpenTofu inventory together):**
   - Ensure apex `ksio2124.com` has valid `A` (`themis` WAN IPv4) and `AAAA` (`themis` WAN IPv6), `proxied = false` (matching current apex/DNS-01 behavior unless Cloudflare proxy mode is explicitly adopted across origin TLS).
   - Remove `immich.ksio2124.com` `A` and `AAAA` records and create `immich.ksio2124.com` `CNAME -> ksio2124.com` (`ttl = 1`, `proxied = false`).
   - Verify via `https://cloudflare-dns.com/dns-query?name=immich.ksio2124.com&type=CNAME` (and `A`/`AAAA`) that `immich.ksio2124.com` resolves through `ksio2124.com` to `themis` WAN IPv4 and WAN IPv6.
2. **Update NixOS config (only after CNAME is live):**
   - Remove `"immich.ksio2124.com"` from `services.cloudflare-ddns.ip4Domains` in `modules/hosts/themis/server.nix`.
   - Keep `"ksio2124.com"` in `services.cloudflare-ddns.domains`.
   - Keep container `nginx`, `security.acme`, and ports `80`/`443` in `modules/services/immich.nix` during Stage 2.
   - Update `modules/checks/immich-single-ingress.nix` to assert `"immich.ksio2124.com"` is absent from `ip4Domains`, `domains`, and `ip6Domains`.
   - Format, lint, build without activation on `themis`, review, and activate only after explicit approval.
3. **Verify post-cutover:**
   - Run `bash scripts/verify-immich-single-ingress.sh --stage stage2-post-cutover`.
   - Test `https://immich.ksio2124.com/api/server/ping` from an off-LAN dual-stack / IPv6 client (e.g., mobile LTE/5G) and inspect `themis` `/var/log/nginx/access.log` to confirm external IPv6 hits land on host `nginx`.

### Stage 2 rollback

1. In Cloudflare / OpenTofu, replace `immich.ksio2124.com` `CNAME` with the prior `A` (`themis` WAN IPv4) and `AAAA` (container delegated IPv6 or `themis` WAN IPv6).
2. Revert the `ip4Domains` removal (or switch back to the previous `themis` generation). Container `nginx` IPv6 fallback remains active throughout Stage 2.

## Stage 3: Post-Cutover Drain & Container Nginx/ACME Cleanup

Do **not** execute Stage 3 in the same change as Stage 2. Wait until:
- Stage 2 DNS cutover has been live past DNS TTL (`300s`) and client resolver/app cache drain.
- External off-LAN IPv6 requests for `immich.ksio2124.com` are observed succeeding on `themis` host `nginx`.
- Container `immich` `nginx` shows zero active 80/443 connections and no ongoing external client traffic:
  ```sh
  bash scripts/verify-immich-single-ingress.sh --stage stage3-drain
  nixos-container run immich -- tail -n 50 /var/log/nginx/access.log
  ```

### Cleanup changes

1. In `modules/services/immich.nix`, remove `services.nginx`, `security.acme`, and `networking.firewall.allowedTCPPorts = [80 443]` from `containers.immich` (retain `services.immich.openFirewall = true` for port `2283`).
2. Update `modules/checks/immich-single-ingress.nix` to assert container `nginx` is disabled and `80`/`443` are no longer opened on `containers.immich`.
3. Build, check, and deploy to `themis` after approval.

### Stage 3 rollback

- Activate the prior `themis` generation (`nixos-rebuild switch --rollback` or revert the Stage 3 commit) to restore container `nginx` and `security.acme`.
