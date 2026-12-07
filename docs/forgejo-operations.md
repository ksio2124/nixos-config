# Forgejo on Themis

Forgejo is at <https://forgejo.ksio2124.com/>. The host nginx terminates TLS;
Forgejo runs in the persistent `forgejo` NixOS container on `br-isolated`.
Public DNS is a DNS-only CNAME to the apex, managed with the Cloudflare
OpenTofu state. Unbound supplies the LAN split-horizon addresses. Git uses
HTTPS; Forgejo SSH and public registration are disabled.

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
