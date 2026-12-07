# br-isolated IPv6 address allocations

Bridge `br-isolated` (defined in `modules/hosts/themis/router.nix`) uses the
`fdcf:4b47:cf30::/64` ULA prefix. Each container gets a static `localAddress6` on this
bridge. Allocated addresses:

| Address              | Container    | Module                                |
|-----------------------|--------------|----------------------------------------|
| `fdcf:4b47:cf30::10`  | postgresql   | `modules/services/postgresql.nix`     |
| `fdcf:4b47:cf30::11`  | nextcloud    | `modules/services/nextcloud.nix`      |
| `fdcf:4b47:cf30::12`  | onlyoffice   | `modules/services/onlyoffice.nix`     |
| `fdcf:4b47:cf30::13`  | immich       | `modules/services/immich.nix`         |
| `fdcf:4b47:cf30::14`  | anki-sync-server | `modules/services/anki-sync-server.nix` |
| `fdcf:4b47:cf30::17`  | garage       | `modules/services/garage.nix`         |
| `fdcf:4b47:cf30::18`  | mosquitto    | `modules/services/mosquitto.nix`      |
| `fdcf:4b47:cf30::19`  | headscale    | `modules/services/headscale.nix`      |
| `fdcf:4b47:cf30::1a`  | forgejo      | `modules/services/forgejo.nix`        |

When adding a new container service, pick the next unused address and add a row here.

(`::15`-`::16` are not currently allocated to any container.)

The mailserver uses a separate point-to-point veth (`ve-mailserver`) alongside
its existing IPv4 link. Its internal IPv6 addresses are `fdcf:4b47:cf30:1::1`
on the host and `fdcf:4b47:cf30:1::2` in the container; these are outside the
`br-isolated` allocation table above.

The independent `openclawvm` guest uses the libvirt bridge `virbr-openclaw`,
separate from `br-isolated`. DHCP reserves `192.168.76.2` for its fixed MAC;
themis provides NAT through `wan`. SSH from themis directly to that address.
See the repository README for usage.
