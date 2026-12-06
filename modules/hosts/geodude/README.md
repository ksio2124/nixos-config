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

## Ethernet investigation (2026-12-06)

The operator identified Geodude as `192.168.1.235`. From Themis, the
address replied to ping and presented an SSH key on TCP port 22. Themis
observed MAC address `ea:9e:22:3b:8f:2f` on `br0`. The presented ED25519
fingerprint was `SHA256:yDs+UYFcdC6IiWsxA3iZ+xNr8A2oVJHOfxLvyxGAth8`.
The owner independently confirmed this fingerprint at Geodude's console.
With the host key pinned, both `root` and `jack` rejected the OpenClaw VM
key presented via a TCP relay on Themis. Native SSH forwarding on
Themis was denied. Noninteractive login attempts from Themis using the
default SSH identities of its `root` and `jack` accounts also failed for
both Geodude accounts. The repository restricts the VM's root key to
`192.168.76.2`, while Geodude sees a connection relayed by Themis as
coming from Themis. The deployed authorization settings remain unknown.

Earlier SSH key rejections and forwarding tests applied to
`192.168.1.131`, a separate candidate address.

### Benchmark plan before SSH authorization

The baseline was pending an authorized Geodude login or console access.
Record the active generation, root mount layout, and
recovery path before planning activation. Use the boot-only procedure
above if the root layout still needs to migrate.

Start with repeated single-stream TCP tests in both directions against
Themis's `192.168.1.1` address, using receiver throughput and sender
retransmits. Record negotiated link parameters, interface counters, CPU
load, and Ethernet IRQ distribution. Keep the test duration, warm-up, and
stream counts fixed when comparing temporary affinity or offload changes.
Restore each setting and rerun the baseline before retaining a change.
Run the Nix memory preflight on Themis once a measured change is ready
to build.

## Ethernet measurements after SSH authorization

Direct root SSH from `192.168.76.2` succeeded with the owner-verified key
when Themis temporarily allowed forwarding to `192.168.1.235:22`.
The board was running
`73jfpswyg4zhm3iafp5yxvmvzq9k83gs-nixos-system-geodude-27.05.20261201.c555305`.
The root filesystem was tmpfs and `/persistent` was ext4 on
`/dev/mmcblk0p2`, mounted with `noatime`. SSH and NetworkManager were active.
Geodude root could also authenticate to the configured Themis builder
at `192.168.1.1` with strict host-key checking.

The `st_gmac` driver on Linux 6.18.66 negotiated 1000BASE-T full duplex
with MTU 1500. The device had one RX and one TX queue. RX and TX checksum
offload, scatter-gather, GSO and GRO were enabled. TCP segmentation was
fixed off. The Ethernet IRQ was processed on CPU 0 and RPS was disabled.

iperf3 3.21 ran on both ends. Each result is TCP receiver throughput in
Mbit/s after a two-second warm-up and five-second measured interval.
Forward means Geodude sent to Themis at `192.168.1.1`. Reverse uses
`-R`. Each row uses one stream unless specified.

| Trial | Forward | Reverse |
| --- | ---: | ---: |
| Initial baseline, three runs | 886, 871, 888 | 941, 941, 941 |
| Client on CPU 0 | 593 | 913 |
| Client on CPU 2 | 889 | 941 |
| Ethernet IRQ on CPU 3 | 885 | 941 |
| Ethernet IRQ on CPU 3, client on CPU 2 | 880 | 940 |
| RPS on CPUs 1–3 | 797 | 941 |
| Performance governor, two runs | 879, 883 | 941, 936 |
| Four parallel streams, aggregate | 659 | 942 |
| Zero-copy, interrupted trial | 769 | — |
| Follow-up baseline before TX coalescing | 883 | 941 |
| TX coalescing at 64 frames, two runs | 883, 884 | 941, 942 |
| TX coalescing at 128 frames, two runs | 893, 877 | 942, 942 |
| Zero-copy, completed follow-up | 824 | 941 |
| Follow-up baseline after TX coalescing | 876 | 941 |
| RX coalescing requested at 80 µs (79 µs readback) | 888 | 940 |
| RX comparison near the default (325 µs readback) | 892 | 941 |

TX coalescing held the timer at 5,000 µs and changed only the frame
threshold from its default of 25. The 893 Mbit/s run at 128 frames
was followed by 877 Mbit/s at the same setting. The TX coalescing
trials reported zero sender retransmits. Geodude's interface error
and drop counters did not increase over that series.

The driver rejected 650 µs for RX coalescing. Requesting 327 µs
returned 325 µs, so the final cleanup requested 328 µs and verified
the original 327 µs readback.

The tests found no repeatable throughput gain from a NIC or CPU
setting. Pinning the client to CPU 0, enabling RPS, running four
streams, and using zero-copy each reduced send throughput in these
trials. The follow-up baselines were 876–883 Mbit/s sending and
941 Mbit/s receiving. The board stayed on the generation recorded
above. No Nix evaluation, build, or activation was run for these trials.

Afterward, IRQ 58 allowed CPUs 0–3 and used CPU 0, RPS was disabled,
and the governor read `schedutil`. RX and TX coalescing matched the
original readbacks. SSH and NetworkManager were active. Themis had
no listener on TCP 5206 and both temporary firewall entries were
removed. The independent iperf3 server, PID 171972, was still
running on Themis.

## Reproducing the historical Ethernet settings

The historical profile used 1,024 RX and TX descriptors, the Ethernet
IRQ on CPU 0, RPS on CPUs 1–3, a 128 µs RX coalescing request, and 25
TX frames. The trial unit applied the profile after NetworkManager brought
`end0` online and resolved the IRQ at startup. History used IRQ 61,
and the test boot used IRQ 58. The unit was removed from the source
after the TX regression.

The driver advertised 1,024 descriptors in both directions and accepted
both ring changes. Generation 9 applied both 1,024-entry rings, an IRQ
affinity of CPU 0 with CPU 0 effective, and RPS mask `e`. It reported
126 µs for the 128 µs request and 25 TX frames with the existing 5,000 µs
TX timer.

| Generation and test | Geodude sends (Mbit/s) | Geodude receives (Mbit/s) |
| --- | ---: | ---: |
| 8, original baseline | 884, 887, 886 | 941, 942, 941 |
| 9, historical profile | 795, 801, 793 | 939, 941, 941 |
| 8, restored baseline | 892, 887, 886 | 941, 941, 942 |

Each phase used three single-stream iperf3 3.21 tests in each direction
against Themis, with a two-second warm-up and five seconds of measurement
per run. All sender retransmit totals were zero. Geodude's interface
error and drop counters held steady during the generation 9 series.
Median send throughput fell by 10.3%, from 886 to 795 Mbit/s. Median
receive throughput was 941 Mbit/s in all phases.

Themis ran Alejandra and `scripts/check-nix.sh` through `nix develop`,
evaluated `nixosConfigurations.geodude.config.system.build.toplevel.drvPath`,
and realized its already-built output with `nix build --no-link`.
Each Nix command used one job and two cores. The recheck measured
peak client RSS of 160,252 KiB for checks, 729,820 KiB for evaluation,
and 41,664 KiB for cached realization. Each exited zero. These figures
cover the client processes. The initial build's peak memory is unavailable.
The evaluated derivation and realized output matched the pre-interruption
build records. The closure diff contained the Ethernet unit and its
script. Generation 9 activated and the tuning service, SSH, and
NetworkManager were active on reconnect. The switch logged warnings
for `/etc/subuid` and `/etc/subgid`.

The board was returned to generation 8 following the measured throughput
regression. The rollback restored 512 RX and TX descriptors, 327 µs RX
coalescing, 25 TX frames, IRQ affinity allowing CPUs 0–3 with CPU 0
effective, and disabled RPS. Geodude send throughput recovered to a
median of 887 Mbit/s. SSH and NetworkManager were active. Themis's
temporary firewall entries were removed and its pre-existing iperf3
listener on TCP 5201 was preserved.

## Generation 8 follow-up

The follow-up found generation 8 current in both the running system and
the system profile, with the historical tuning unit absent and SSH and
NetworkManager active. The journal showed the generation 9 unit stopping
during rollback. Themis still had its pre-existing iperf3 listener on
TCP 5201 and no listener on the earlier trial port, TCP 5206.

A profiled baseline measured 885 Mbit/s TX and 941 Mbit/s RX with zero
TCP retransmits. Over the TX run including warm-up, CPU 0 was about 95%
busy, mainly in softirq, and handled about 20,000 Ethernet interrupts.
The Geodude iperf3 sender reported 81% of one CPU, almost all system time.
Themis's receiver reported 4%. Error, drop, DMA underflow, and RX buffer
unavailable counters held steady in the sampled tests. Together with
fixed-off hardware TCP segmentation, these measurements point to packet
processing on Geodude as the likely TX limit. They do not isolate a
specific kernel function or rule out driver and DMA costs. RX already
reaches the expected single-stream TCP throughput for this gigabit
path at MTU 1500.

### Source validation

Themis had about 10 GiB of available RAM and 7 GiB of available swap
before the checks. The SSH session and Nix daemon cgroup hierarchy
exposed no finite memory maximum or high threshold. The existing
Nix daemon was idle. Prior client evaluation took about 713 MiB RSS.
The follow-up used one Nix job and two cores with headroom for the
daemon worker and host services. The timings below are peak client RSS,
not aggregate daemon and system memory.

| Themis command | Peak client RSS (KiB) | Outcome |
| --- | ---: | --- |
| `nix develop path:. -c …` with Alejandra and `scripts/check-nix.sh` | 160,632 | Exit 129, initial snapshot lacked a Git index for the whitespace check |
| Same checks with a temporary Git index | 160,980 | Exit 0 |
| `nix eval --raw path:.#nixosConfigurations.geodude.config.system.build.toplevel.drvPath` | 729,980 | Exit 0 |
| `nix build --no-link --print-out-paths path:.#nixosConfigurations.geodude.config.system.build.toplevel` | 328,344 | Exit 0 |

All commands used `--no-write-lock-file --max-jobs 1 --cores 2`.
The build realized the exact system store path already running as
generation 8. No switch or reboot was needed to put the source cleanup
into effect.

## Paired Ethernet follow-up

The interrupted worker's completed samples used iperf3 3.21 against
Themis at `192.168.1.1:5201`, with one TCP stream, a two-second warm-up,
and five seconds of measurement. Values below are receiver throughput
in Mbit/s. Each entry lists the preceding baseline and its trial,
in that order.

| Interrupted worker trial | Geodude sends | Geodude receives |
| --- | ---: | ---: |
| GSO off, pair 1 | 891 → 889 | 941 → 941 |
| GSO off, pair 2 | 882 → 864 | 940 → 941 |
| TX nocache copy on, pair 1 | 890 → 882 | 941 → 941 |
| TX nocache copy on, pair 2 | 890 → 882 | 941 → 940 |
| TCP MSS 1,200 bytes, completed pair | 887 → 818 | 941 → 929 |

All completed tests had zero sender retransmits. The continued run
started with GSO and GRO on, TX nocache copy off, 512 descriptors in
each direction, RX coalescing at 327 µs, TX coalescing at 5,000 µs
and 25 frames, RPS off, and the `schedutil` governor. IRQ 58 allowed
CPUs 0–3 and was effective on CPU 0. The running and profile system paths
still matched generation 8. SSH and NetworkManager were active.
No Geodude iperf process survived the interruption.

The continuation ran two pairs per variant, interleaving a fresh baseline
before each trial, then ran a final restored baseline. The client
command was `iperf3 -c 192.168.1.1 -p 5201 --connect-timeout 2000 -O 2 -t 5 -V`
with `-R` for receive and an outer 15-second timeout. The affinity trials
set only the `end0` IRQ's `smp_affinity_list` to `3` and verified the
effective CPU before testing. The other trials added `-M 1200` or
`-l 1M` to the client command. The client itself was unpinned.

| Continuation trial | Geodude sends | Geodude receives |
| --- | ---: | ---: |
| IRQ on CPU 3, pair 1 | 890 → 889 | 942 → 941 |
| IRQ on CPU 3, pair 2 | 885 → 891 | 941 → 941 |
| TCP MSS 1,200 bytes, pair 1 | 887 → 827 | 941 → 929 |
| TCP MSS 1,200 bytes, pair 2 | 882 → 814 | 941 → 929 |
| 1 MiB client write length, pair 1 | 880 → 844 | 941 → 941 |
| 1 MiB client write length, pair 2 | 875 → 875 | 941 → 941 |
| Final restored baseline | 883 | 941 |

Sender retransmits were zero and Geodude's interface error and drop
counters held steady. Moving the IRQ produced no repeatable throughput
gain. At the smaller MSS, sender CPU rose from 79–81% to about 97–98%
while throughput fell in both directions. That supports packet
processing overhead as a contributor to the TX limit at MTU 1500.
Increasing the write length yielded no throughput improvement.

The final readback matched the starting settings, including IRQ 58
allowed on CPUs 0–3 and effective on CPU 0. Geodude had no remaining
iperf3 process and SSH and NetworkManager were active on generation 8.
Themis had no worker rules or sets and its existing TCP 5201 listener
was still PID 171972. This follow-up changed only this README in the
repository. No Nix evaluation, build, or activation was needed.

## Experimental CPU OPP (2026-12-06)

The Geodude configuration adds only the experimental 1.392 GHz / 1.35 V CPU
OPP through a ROCK64-specific device-tree overlay. It preserves the stock OPPs,
CPU governor and thermal trips. Longer stability validation remains necessary;
the 1.512 GHz test point is not retained in the final configuration.

Themis built the test generation with `nix build --no-write-lock-file --max-jobs
1 --cores 2 --no-link path:.#nixosConfigurations.geodude.config.system.build.toplevel`;
the client peak RSS was 427,148 KiB (not aggregate daemon memory). The generated
DTB contained 1.392 GHz and 1.35 V. On Geodude, generation 10 booted and exposed
1,392,000 kHz. A 10-second PBKDF2-HMAC-SHA256 CPU test measured 414.29 and
1,600.42 iterations/s at one and four workers at stock, versus 440.00 and
1,744.32 at the experimental OPP. The respective four-worker peaks were 59.545
and 65.000 C. These single short runs are not conclusive comparisons.

A four-worker correctness smoke test stopped at the 68 C guard after 20.04 s,
with zero mismatches in 34,566 iterations; it did not complete the planned 60 s.
The test capped the running system at 1,296,000 kHz. Boot generation 8 was
restored as the default with `nix-env -p /nix/var/nix/profiles/system
--switch-generation 8`, followed by generation 8's `switch-to-configuration
boot`. Generation 10 remained running at the temporary stock cap; generation 8
is the stock default on the next boot. No reboot was performed for the rollback.
The 1.392 GHz point was not validated for sustained use by that first test.

### Follow-up with a 90 C test cutoff

The live thermal zone exposed passive trips at 70 C and 85 C and a critical
trip at 95 C. The `vdd_arm` regulator reported a configured maximum of 1.45 V;
that configuration is not proof of a safe silicon voltage. With passive cooling,
four workers checked PBKDF2 results repeatedly for 180 seconds per OPP. The
1.392 GHz run peaked at 79.615 C, recorded zero mismatches in 311,884 iterations,
and sampled 1.392 GHz throughout. The 1.512 GHz run peaked at 88.846 C, recorded
zero mismatches in 320,498 iterations, and sampled 1.512/1.392/1.296/1.200 GHz
354/256/86/12 times respectively; CPU cooling state reached 3. Neither short
test establishes long-term stability. The 1.512 GHz point approached the 90 C
guard and throttled; higher voltage or frequency was not tested.

Themis built generation 11 with `nix build --no-write-lock-file --max-jobs 1
--cores 2 --no-link path:.#nixosConfigurations.geodude.config.system.build.toplevel`;
client peak RSS was 415,796 KiB, excluding daemon memory. After testing, the
running generation 11 was capped to 1.296 GHz, and generation 8 was restored as
the next-boot default. This was not a running-generation rollback. At that time
the experimental source still enabled both test OPPs.

### Temporary 92 C throttle test

The CPU and GPU cooling maps actually point to trip 1 (85 C), not trip 0
(70 C). Temporarily changing trip 1 to 92 C and testing 1.512 GHz / 1.45 V
reached the independent 93 C stop after 84.25 seconds (peak 93.214 C).
Four workers reported zero mismatches in 156,087 iterations. Frequency
samples were 796 at 1.512 GHz and 14 at 1.392 GHz; CPU cooling state reached
1. The test did not complete 180 seconds, so the iteration count is not a
comparable sustained benchmark. The trip was restored to 85 C, critical trip
remained 95 C, and the running clock cap was restored to 1.296 GHz. Generation
11 remained running and generation 8 remained the next-boot default. This was a
temporary runtime adjustment and is not part of the declarative configuration.

### Deployed 1.392 GHz generation

Generation 12 was built on Themis from the final configuration and booted on
Geodude. The generated DTB contains the 1.392 GHz / 1.35 V OPP and omits the
1.512 GHz OPP. The running and profile generations both matched generation 12;
CPU frequency reached 1.392 GHz in a five-second single-core smoke test, with
54.583 C peak. SSH and NetworkManager were active, and no units failed. The
85 C mapped passive trip and 95 C critical trip were unchanged. Stock generation
8 remains available as `nixos-8-default` via serial boot menu; restore its default
with `nix-env -p /nix/var/nix/profiles/system --switch-generation 8` followed by
that generation's `switch-to-configuration boot`, then reboot.

Themis checks used `nix develop --no-write-lock-file --max-jobs 1 --cores 2`
with Alejandra and `scripts/check-nix.sh` (252,356 KiB peak client RSS), then
`nix eval --no-write-lock-file --max-jobs 1 --cores 2 --raw` for the Geodude
system derivation (748,112 KiB), and `nix build --no-write-lock-file --max-jobs
1 --cores 2 --no-link --print-out-paths` for the Geodude system (415,520 KiB).
All succeeded; these are client peaks, not aggregate daemon-worker memory.
The resulting locally built unsigned closure was copied using a one-time
`--no-check-sigs` from the authenticated configured Themis builder. This smoke
test and the prior three-minute test do not establish long-term stability.
