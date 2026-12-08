## To Do
- [ ] BLOCKED: needs owner approval — inventory and update SSH keys on geodude, themis, openclaw-vm, and deli13; agree on key scope and a safe rotation plan before changing or removing keys.
- [ ] Resolve themis mailserver/Nixpkgs release mismatch: update NixOS Mailserver when a compatible 27.05 release is available, or evaluate pinning the mailserver container to Nixpkgs 26.11; review migrations and rollback, and validate before deployment.
- [ ] Review `tofu plan` changes (4 add, 32 change, 4 destroy) before applying
- [ ] Decide ingress host: `vm_ipv4=157.131.126.2` currently used (shared NAT); themis IPv4 recommended per single-ingress design
- [ ] Run `tofu apply` when ready to manage Cloudflare via terraform

## Done
- [x] Rebuild nixos-rebuild switch (activated sops secret + opentofu install)
- [x] Cloudflare API token added to sops-encrypted config.yaml + secret uncommented in home.nix (commit 07ddd23)
- [x] main.tf models complete Cloudflare inventory (36 records: 12 A, 15 AAAA, 4 CNAME, 1 MX, 4 TXT) (commit 72130f0)
- [x] All 36 records imported into terraform state via `tofu import`
- [x] `tofu init` succeeded, provider cloudflare v4.52.11 installed
- [x] ACP: add `--dangerously-skip-permissions` to antigravity ACP agent (merged PR #5)

## Blocked
- [ ] Plugin installs or config changes requiring owner approval