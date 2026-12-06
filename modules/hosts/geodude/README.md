# Rock64 preservation

The preservation module follows `deli13`'s layout. `/` becomes a fresh tmpfs
on each boot, capped at 512 MiB (allocated on demand). The existing ext4 SD
partition mounts at `/persistent` with `noatime`. Nothing is reformatted,
deleted, or copied to a new partition.

The current directories are reused at their original paths:

- `/boot`, `/nix`, `/home`, `/tmp`, and `/var/tmp` are bind mounts from the
  corresponding directories under `/persistent`.
- Preservation mounts `/var/lib`, `/var/log`, `/var/cache`, `/var/spool`,
  `/root`, `/etc/ssh`, `/etc/nixos`, and NetworkManager's saved connections.
- `/var/lib` and `/etc/machine-id` are available in the initrd.
- Userborn reuses `/persistent/etc` for the account database, including
  existing passwords. The primary login is `jack`; the SD image's temporary
  `nixos` account has been removed. Its home directory is left on disk.

Keeping `/boot` on the existing partition is essential: U-Boot reads
`/boot/extlinux/extlinux.conf`, the kernel, initrd, and device trees directly
from that partition before the temporary root exists. Keep the provisioned
U-Boot environment unchanged, including `ramdisk_addr_r=0x10000000` and
`fdt_addr_r=0x20000000`.

Files outside the preserved paths do not appear in the new temporary root
after reboot. Existing files remain accessible under `/persistent`; inspect
any additional manually managed paths before the first boot. This setup
does not provide a backup against SD-card failure.

## First activation

Do not use a live `nixos-rebuild switch` to migrate the root filesystem.
After approving activation and with serial/U-Boot recovery access available,
install the new boot generation and reboot:

```sh
sudo nixos-rebuild boot --flake .#geodude
sudo systemctl reboot
```

No preparatory copying or repartitioning is required. Boot-only activation
leaves the running root filesystem and account-management implementation
unchanged until reboot. Keep an older extlinux boot entry: it can boot the
existing ext4 root layout directly. Older generations still declare the
`nixos` account and can recreate it; the updated configuration omits it.

After boot, check that `/` is tmpfs, `/persistent` is the SD partition,
`/boot` and `/nix` refer to the existing disk directories, SSH and networking
work, account IDs/passwords are retained, and no units failed:

```sh
for path in / /persistent /boot /nix /home; do
  findmnt --mountpoint "$path"
done
systemctl --failed
systemctl is-active sshd NetworkManager
```

Reboot a second time and verify a marker created in `/home/jack` survives
while one created directly under `/` disappears. Remove the markers after
the check. The persistence and boot behavior still require this real-board
reboot validation; a successful Nix build cannot establish them.
