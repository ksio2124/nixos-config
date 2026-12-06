# nixos-config

My personal NixOS and Home Manager configurations for machines, development
environments, and self-hosted services. This repository keeps system settings,
applications, and user environments in version control so I can rebuild them,
share configuration between machines, and track how my setup changes over time.

It uses Nix flakes, flake-parts, and import-tree to organize reusable modules.
Nixpkgs follows `nixos-unstable`; `flake.lock` records the selected input revisions.
Home Manager also manages a standalone user environment on a non-NixOS machine.

## Configurations

| Flake output | Platform | Purpose |
| --- | --- | --- |
| `nixosConfigurations.deli13` | `x86_64-linux` | NixOS Plasma desktop for deli13 |
| `nixosConfigurations.themis` | `x86_64-linux` | NixOS host with routing, storage, and self-hosted services |
| `nixosConfigurations.openclawvm` | `x86_64-linux` | Independent disk-booted NixOS guest hosted by themis |
| `nixosConfigurations.xieshi` | `x86_64-linux` | NixOS host with desktop and device configuration |
| `homeConfigurations."jack@deli13"` | `x86_64-linux` | User applications and development environment for deli13 |
| `homeConfigurations."jack@themis"` | `x86_64-linux` | User applications and development environment for themis |
| `homeConfigurations."jack@xieshi"` | `x86_64-linux` | User applications and development environment for xieshi |
| `homeConfigurations."droid@pixy-vm"` | `aarch64-linux` | Standalone Home Manager environment for droid |

## Repository layout

- `flake.nix` and `flake.lock`: dependencies and flake output composition.
- `modules/hosts/`: machine-specific NixOS settings, hardware, networking, and storage.
- `modules/home/`: per-user Home Manager configurations.
- `modules/services/`: reusable service definitions, including Nextcloud, Immich,
  Garage, PostgreSQL, mail, and the self-managed VM. See the
  [service networking notes](modules/services/README.md) for address allocations.
- `modules/*.nix`: shared configuration for shells, editors, development tools,
  browsers, desktop applications, and Nix itself.
- `home.template.nix` and `nixos.template.nix`: starting points for new configurations;
  review and adapt their contents before use.

Files under `modules/` are discovered by import-tree. They export named
`flake.nixosModules` or `flake.homeModules`, which host and user configurations
compose through their `imports` lists. Defining a service module does not by itself
enable that service on every host.

## Building and applying

### Self-managed OpenClaw VM on themis

`modules/services/openclawvm.nix` declares an independent QEMU/KVM guest through
NixVirt and libvirt. It has 2 vCPUs, 8 GiB RAM, and a 64 GiB persistent QCOW2 disk
at `/var/lib/openclawvm/root.qcow2`. The guest enables zstd-compressed zram swap
sized at 50% of RAM. It boots its own systemd-boot through UEFI,
with no host store or directory shares. The disk is seeded only when missing;
libvirt creates and preserves its UEFI variables. Host rebuilds preserve guest
changes. After an approved host switch, NixVirt starts the guest at boot.

Normal host rebuilds do not build the guest bootstrap image. To provision a new
VM disk on themis, first build and stage the image before starting the service:

```sh
nix build .#nixosConfigurations.openclawvm.config.system.build.image --out-link /tmp/openclawvm-bootstrap
sudo install -d -m 0700 -o qemu-libvirtd -g qemu-libvirtd /var/lib/openclawvm
sudo install -m 0600 -o qemu-libvirtd -g qemu-libvirtd /tmp/openclawvm-bootstrap/openclawvm.qcow2 /var/lib/openclawvm/bootstrap.qcow2
sudo systemctl start openclawvm-disk.service
```

The service copies the staged image only if `root.qcow2` does not already exist.
Keep or remove the staged bootstrap image after provisioning as desired.

Like themis and xieshi, openclawvm is defined in
`modules/hosts/openclawvm/configuration.nix` and uses the repository's root
`flake.nix` and `flake.lock`. There is no separate guest flake.

The `vm` account has passwordless sudo. On first activation, a writable snapshot
of this repository is seeded at `/etc/nixos`, excluding secret directories,
`.env` files, and Git metadata. Other hosts' secret files are never copied.
Inside the guest:

```sh
cd /etc/nixos
vim modules/hosts/openclawvm/configuration.nix
sudo nixos-rebuild switch --flake .#openclawvm
sudo reboot
```

The guest selects its own OS generation and kernel after reboot. Its copy starts
with the shared lock file and can subsequently be edited independently. Guest
changes stay on the guest disk; they are not automatically written back to themis.
The host still controls virtual hardware and disks.

Inside the guest, Preservation bind-mounts `/home/vm`, `/etc/nixos`, `/etc/ssh`,
`/var/lib`, and `/var/log` from `/persistent` on the same guest disk. This keeps
OpenClaw state, Codex credentials, configuration edits, and SSH keys together with
explicit preservation rules. The root remains persistent; this is not a root-wipe
setup or a backup. These mounts are prepared before first-boot activation where
needed. Do not apply these preservation rules to an existing populated guest
without first migrating those directories into `/persistent`.

OpenClaw is installed through its official Home Manager module and runs as the
`vm` user's `openclaw-gateway.service`. Lingering starts the user service at boot.
It has passwordless sudo inside the guest, and Codex is installed both for the
user and on the agent's tool PATH. No account credentials are copied from themis.
A private gateway token is generated inside the guest at
`~/.config/openclaw/gateway-token`; the service reads it at runtime. OpenClaw's
configuration is managed by `modules/hosts/openclawvm/home.nix`; edit that file
and rebuild the guest to change it.

OpenClaw uses OpenRouter's free model router. Set its API key inside the
guest (keep the file private and out of the Nix configuration), then restart the
gateway. Authenticate Codex separately so OpenClaw can invoke the local CLI:

```sh
install -d -m 700 ~/.config/openclaw
umask 077
read -rs -p 'OpenRouter API key: ' openrouter_key; echo
printf 'OPENROUTER_API_KEY=%s\n' "$openrouter_key" > ~/.config/openclaw/openrouter.env
unset openrouter_key
systemctl --user restart openclaw-gateway
codex login
systemctl --user status openclaw-gateway
OPENCLAW_GATEWAY_TOKEN="$(cat ~/.config/openclaw/gateway-token)" openclaw health
```

OpenRouter serves the model remotely and may charge for requests; Codex runs in
the guest. Ask OpenClaw to use the installed Codex CLI for a coding task.

#### ACP token efficiency

Home Manager installs concise reply and RTK guidance at
`~/.openclaw/acpx/codex-home/AGENTS.md`. The deployed OpenClaw Codex ACP wrapper
sets `CODEX_HOME` to that directory before launching the adapter. Offline
`debug prompt-input` showed both isolated-home and workspace instructions in
Codex CLI 0.172.0 and in Codex 0.169.0 bundled with adapter 2.2.2. Codex can prefer
`AGENTS.override.md` in the same directory when present. Start a fresh ACP
session to check the policy after deployment. [Codex instruction discovery](https://learn.chatgpt.com/docs/agent-configuration/agents-md)

The Gateway already provides RTK on its runtime PATH. Codex can opt into compact
output for supported inspection commands and run the native command directly
for complete diagnostics, exact exit status, or machine-readable output. The
Gateway's RTK rewrite and Caveman plugins operate at the OpenClaw layer. The
ACP policy uses Codex's own instruction discovery and requires no OpenClaw skill
injection or ACP stream filtering.

Antigravity CLI 1.5.21 responded to ACP `initialize`. A disposable uncredentialed
home reached an authentication requirement on `session/new` before either
candidate rule file was opened. Google documents CLI discovery of
`~/.gemini/config/AGENTS.md` and workspace `AGENTS.md` during prompt expansion.
Rule discovery in an authenticated Antigravity ACP turn remains unverified, so
this configuration installs the policy only for Codex ACP. Other ACP harnesses
have no managed efficiency instructions here. [Antigravity CLI rules](https://antigravity.google/docs/rules/)

The gateway listens on guest loopback port 18789. From themis, use an SSH tunnel
for the dashboard:

```sh
ssh -i ~/.ssh/themis -L 18789:127.0.0.1:18789 vm@192.168.76.2
```

Then open `http://127.0.0.1:18789` and supply the guest-generated gateway token.

Libvirt creates bridge `virbr-openclaw` with DHCP/DNS and reserves
`192.168.76.2` for the guest. Themis's existing NixOS NAT/firewall supplies outbound
internet access through `wan`. The bridge allows DHCP and DNS to the host; it is
not an internet-only isolation policy. Connect from themis with:

```sh
ssh -i ~/.ssh/themis vm@192.168.76.2
sudo virsh --connect qemu:///system console openclawvm
```

Exit the console with Ctrl+]. The previous localhost SSH port 2223 is no longer
used. Libvirt manages startup, console access, NVRAM, and graceful shutdown.
`virtualisation.libvirtd.onShutdown = "shutdown"` requests guest shutdown when
themis shuts down. NixVirt uses `restart = false` to preserve running guests during
host rebuilds; apply hardware changes with a deliberate shutdown/start:

```sh
sudo virsh --connect qemu:///system shutdown openclawvm
# Wait for `domstate openclawvm` to report "shut off", then:
sudo virsh --connect qemu:///system start openclawvm
```

NixVirt owns the complete system-libvirt domain and network lists. Define future
system-libvirt guests and networks alongside this configuration; unmanaged ones
on the same connection would be removed. Storage pools are left unmanaged.
Existing legacy VM disks are not moved or deleted by this change.

Build without switching the host:

```sh
nix build --no-link .#nixosConfigurations.openclawvm.config.system.build.image
```

### Host and user configurations

Run these commands from the repository root with Nix flakes enabled. Choose the
configuration for the target machine and use a compatible builder for its platform.
These configurations contain machine-specific hardware, paths, and accounts.

Build a NixOS configuration before applying it:

```sh
nixos-rebuild build --flake .#themis
```

After reviewing the build, explicitly switch on the intended NixOS host:

```sh
sudo nixos-rebuild switch --flake .#themis
```

For a standalone Home Manager environment, with `home-manager` installed:

```sh
home-manager build --flake '.#droid@pixy-vm'
# Apply after reviewing the build:
home-manager switch --flake '.#droid@pixy-vm'
```

Substitute `xieshi`, `jack@themis`, or `jack@xieshi` as appropriate. Build commands
do not activate a generation; switch commands change the running system or user
environment. When working through an agent, switching requires explicit approval.
New files referenced by a Git-backed flake must be added to Git before building.

## Making changes

Inspect the relevant host or user configuration and shared module first. Put
machine-specific settings in that machine's configuration and reusable settings in
a shared module, following the existing structure and formatting. Build the affected
configuration before switching it.

Secrets are managed with sops-nix and age. Activation of secret-backed services
requires the appropriate decryption keys on the target machine. Never commit
plaintext credentials or private keys. Agent work must not read or expose
`modules/hosts/*/secrets/` or `.env` files.

## deli13 TODO

- [x] Set up Lanzaboote for Secure Boot.
- [x] Configure encrypted swap and zswap.
- [x] Move swap onto persistent storage when setting up Preservation.
- [x] Set up preservation.
- [x] Keep `/tmp` and `/var/tmp` on the encrypted SSD using persistent bind mounts, with mode `1777` and `boot.tmp.useTmpfs = false`.
- [x] Keep `/home` persistent, including `/home/jack/.cache`, and `/nix` on disk.
- [x] Configure age-based cleanup for persistent temporary directories.

See [deli13 Preservation setup and recovery](modules/hosts/deli13/PRESERVATION.md)
for the filesystem layout, validation commands, and recovery instructions.

### CPU performance profile and fan control — 2026-11-03

Target: Dell XPS 13 9370, Intel Core i5-8250U / UHD 620, BIOS 1.21.0.

- [x] Add and activate the Dell-specific [fan controller](modules/hosts/deli13/fan-control.nix), using CPU package temperature and both fans.
- [x] Configure fan hysteresis: low at 55°C, high at 70°C, back to low below 62°C, and off below 48°C. Observed speeds are approximately 4,400 / 7,000 RPM.
- [x] Add BIOS-control restoration on service stop/failure, a watchdog, stalled-fan detection, and suspend/resume hooks. Simulated failure tests and the NixOS build passed; live fan transitions were verified.
- [x] Record CPU/GPU benchmarks and diagnose the sustained CPU power cap: MSR PL1 reports 27 W, but the separate enabled MMIO PL1 is 15 W, with an approximately 28-second window. Both report a 51 W burst limit.
- [x] Test a temporary 18 W MMIO PL1 setting and restore 15 W afterward. The setting held during the test; settled power increased from 14.78 to 17.86 W, effective clocks from 2.65 to 2.83 GHz, and throughput from 2,212 to 2,364 events/s (about 7%). Settled peak temperature increased from 67°C to 73°C, with no active thermal/current-limit flags in that window. The initial burst peaked at 90°C during the 18 W trial.
- [x] Add a persistent [25 W MMIO sustained limit](modules/hosts/deli13/cpu-power-limit.nix), as requested on 2026-11-04 after testing fresh MX-4. Apply at boot and resume, verify readback, and restore 15 W on service stop/failure. Stop the raised limit if the custom fan controller stops. BIOS, voltage, MSR limits, and burst limits are unchanged.
- [ ] Add selectable 15 W / enhanced performance profiles coordinated with power-profiles-daemon. The current fixed 25 W configuration applies on both AC and battery, independently of the selected desktop power profile.
- [ ] Verify power-limit write/readback, firmware overrides, reboot and suspend/resume behavior, and restoration on service failure. Avoid repeatedly fighting firmware if it rejects a setting.
- [ ] Validate the fan controller's real suspend/resume, restart, and BIOS-fallback behavior; tune noise and temperature thresholds against sustained workloads if needed.
- [ ] Run longer CPU and combined CPU/GPU tests with temperatures, actual package watts, effective clocks, fan RPM, and active limit flags recorded. Compare repeated runs under matching conditions before choosing a persistent limit or testing a higher one.
- [ ] Build-check the profile configuration and obtain explicit approval before switching generations. Document profile selection, rollback, and benchmark results.

The declarative CPU setting is **25 W** and was activated on 2026-11-04.
The service applies it once at startup and resume; it does not
continuously override firmware changes. To return temporarily to 15 W after
activation, run `sudo systemctl stop dell-cpu-power-limit`; to reapply 25 W, run
`sudo systemctl start dell-cpu-power-limit`. Removing the module and rebuilding
returns to the factory baseline. The custom fan curve remains configured.

Benchmark scripts, raw results, and reports are saved locally under
`/home/jack/benchmarks/`, including `power-20261103-154106/REPORT.md` (15 W)
and `power-20261103-154731/REPORT.md` (18 W). These artifacts are outside this
repository. The 18 W result is a short CPU-only experiment, not a long stability
or battery-life validation. Fresh MX-4 results are in
`power25-alltemps-20261104-103904/REPORT.md` (25 W: 86.8°C final-minute CPU
average, 92°C overall peak) and `power22-alltemps-20261104-104839/REPORT.md`
(matched 22 W paste comparison). These short CPU-only tests do not validate
continuous motherboard regulator temperatures or battery operation.
The later stress run `stress25-hwthrottle-20261104-110241/` reached 99°C during
the initial load, recorded thermal throttling, and averaged 91.3°C in its final
minute before being stopped manually after about 222 seconds. The persistent
25 W setting remains selected; longer-load thermal behavior is not validated.
No custom BIOS is needed for the tested power-limit change.

## Inspiration

- [Misterio77/nix-starter-configs](https://github.com/Misterio77/nix-starter-configs)
- [ryan4yin/nix-config](https://github.com/ryan4yin/nix-config/tree/i3-kickstarter/users)
