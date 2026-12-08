# Forgejo on Themis

Forgejo is at <https://forgejo.ksio2124.com/>. The host nginx terminates TLS;
Forgejo runs in the persistent `forgejo` NixOS container on `br-isolated`.
Public DNS is a DNS-only CNAME to the apex, managed with the Cloudflare
OpenTofu state. Unbound supplies the LAN split-horizon addresses. Public Git
SSH is available on TCP port `22222`, forwarded to the Forgejo container's
private port `2222`; Themis's own SSH remains on port `22`. The Forgejo SSH
username is `forgejo` (matching the advertised clone URLs). Public registration
is disabled.

## Git over SSH

The registered VM key remains in Forgejo's mutable user database, not in the
Nix configuration. Keep the corresponding private key on the client only. The
OpenClaw VM clone URL is:

```text
ssh://forgejo@forgejo.ksio2124.com:22222/ksio2124/nixos-config.git
```

For an independent WAN check, `ssh-keyscan -p 22222 forgejo.ksio2124.com` should
return the Forgejo SSH host key. `git ls-remote` with the clone URL verifies
both SSH public-key authentication and Git access. Themis includes a narrow
hairpin DNAT rule for the OpenClaw VM so it can test the public hostname from
its own network; that is not a substitute for the external TCP probe below.

## Verify

On Themis, check `systemctl is-active nginx unbound container@forgejo` and
`nixos-container run forgejo -- systemctl is-active forgejo`. For independent
WAN verification, run the following on a machine outside the LAN and any VPN:

```sh
bash scripts/verify-forgejo-wan.sh --family 4
bash scripts/verify-forgejo-wan.sh --family 6
```

Both runs validate the public CNAME, TLS, and Forgejo version endpoint. A host
without working IPv6 cannot verify IPv6. For a pre-DNS test, supply
`--resolve ADDRESS` for the appropriate current WAN address. Correlate probe
time and source IP with Themis nginx's access log; a local or hairpin test is
not proof of outside reachability.

## Data and recovery

Container state, including SQLite, repositories, LFS objects, attachments, and
Forgejo's runtime-generated secrets, resides in the persistent container root
under `/var/lib/forgejo`. A NixOS generation rollback does **not** roll back
this mutable data. Before upgrades or migrations, take and verify a consistent
backup using Forgejo's supported dump/restore procedure, including configuration
and secrets, and store a copy off-host. Do not put secrets or backups in Git.

The previous GitHub repository remains a separate copy; it is not an automatic
mirror. Branches, tags, pull requests, issue metadata, releases, LFS and CI
must be inventoried and checked individually before retiring GitHub. Forgejo
Actions needs separate runner configuration: GitHub Actions do not migrate as a
working CI system automatically.
