# Rock64 tuning and hardware tests

Target: `geodude`, Pine64 Rock64, RK3328/Cortex-A53 (four cores), 4 GiB RAM,
32 GB SD card, Linux 6.18.58, Mesa 26.2.5. See `inventory.txt` for the
hardware snapshot and `metrics.json` for machine-readable comparison results.

## Optimization decisions

| Setting | Decision and reason |
| --- | --- |
| Hardware H.264 decode | Both mainline decoder devices successfully tested using GStreamer's stateless V4L2 plugins. Install GStreamer and expose its plugin search path. |
| Compressed swap | Enable LZ4 zram, logical capacity 50% of RAM, no SD backing. This is memory-pressure protection, not extra physical RAM or an unconditional throughput improvement. |
| Swap read clustering | Set `vm.page-cluster=0` for page-at-a-time compressed swap reads. |
| Dirty-page limits | Background writeback at 16 MiB, foreground limit 64 MiB; replace percentage-based limits that permit hundreds of MiB of dirty data on a roughly 15 MiB/s SD card. This bounds buffering; short buffered writes may lose apparent burst throughput. |
| Access timestamps | Mount `/` with `noatime` to avoid access-time metadata writes. Programs relying on atime need a different mount policy. |
| Nix memory budget | Reduce download buffer from 500 MiB to 64 MiB; one build job with four build cores. This bounds resource contention rather than accelerating every build. |
| CPU governor | Compare `schedutil`, `performance`, and `ondemand`, three trials at one and four threads. Retain `schedutil`: single-thread medians are essentially unchanged and four-thread results are noisy under the active interactive session. |
| CPU overclock | Do not exceed the exposed 1.296 GHz operating point. Higher clocks/voltages require device-tree work and stability/power validation outside this simple-settings pass. |
| GPU governor | Keep `simple_ondemand`; GPU already reaches its available 400 MHz under load. A fixed maximum governor is not exposed. |
| SD I/O scheduler | Retain `mq-deadline`: it has the highest median in both tested read patterns; switching schedulers offers no gain. |
| SD read-ahead | Retain 128 KiB: 128/512/2048 KiB yield median cold-file streaming reads of 22.44/22.57/22.35 MiB/s. Less than 1% gain does not justify changing the default. |
| Network offloads | Already enabled where supported; leave them enabled. Ethernet negotiates 1000 Mb/s full duplex. No independent throughput peer was available, so this is not a measured line-rate result. |
| HEVC / video encoding | Neither an HEVC decoder nor a video encoder is exposed by the running media drivers. FFmpeg's stateful H.264 hardware paths fail on this system. Do not claim hardware support from codec listings alone. |
| Kernel / compiler / security | Keep the stock cached kernel and package binaries. No kernel compilation, global CPU compiler flags, voltage changes, or mitigation disabling. |

The final workload reached 67.692 C, only about 2.3 C below the first passive
thermal trip. More aggressive CPU clocks would need additional cooling and
power/stability validation; no overclock was applied.

## Measurements and limitations

`baseline/` is an exploratory pass: package preparation and Nix evaluation
overlapped portions of this pass. Its CPU numbers are not a clean governor
comparison. Large-block SD reads measured about 22.35 MiB/s and writes
14.52 MiB/s. Repeated governor and scheduler tests are in `comparison/`,
without concurrent builds; the interactive agent and other existing sessions
still introduce CPU and I/O noise. Governors are interleaved across trials.
These are short synthetic tests, not statistically conclusive workload studies.

Three-trial medians:

| Governor | One thread, events/s | Four threads, events/s |
| --- | ---: | ---: |
| schedutil | 661.69 | 1966.43 |
| performance | 661.26 | 2122.84 |
| ondemand | 664.98 | 2136.78 |

The schedutil four-thread trials range from 1799.52 to 2218.47 events/s,
overlapping both alternatives. A median increase alone is insufficient to
establish an improvement under this session's variable background load.

| Scheduler | Sequential 4 KiB reads, IOPS | Random 4 KiB reads, IOPS |
| --- | ---: | ---: |
| mq-deadline | 1760.25 | 1530.75 |
| none | 1673.45 | 1488.74 |
| kyber | 1686.13 | 1507.98 |

`readahead/` tests invalidate only the private test file and read it once per
trial. They do not drop global caches or measure repeated warm-cache passes.
The read-ahead setting is restored after the tests.

The H.264 clip is synthetic 1280x720, 30 fps, five seconds, x264 ultrafast.
`v4l2slh264dec.txt` and `v4l2slvideo0h264dec.txt` record successful hardware
decoding through both devices, while `ffmpeg-hardware-*.txt` record the actual
failures. Decode-to-null timings exclude display and audio costs. The two-scene
offscreen GPU run reports the real `Mali450` renderer, about 217 and 201 fps,
with a composite score of 208. This is not the full glmark2 suite.

Additional 640x360, 30-frame smoke tests successfully exercise hardware VP8,
VP9 and MPEG-2 decoding (`*-hardware.txt`). These smoke tests overlap Nix
evaluation and their timings must not be used as performance benchmarks.
`h264-correctness.txt` checks both H.264 decoders against software decoding:
two frames converted to I420 match byte-for-byte. This is a small correctness
check, not a codec conformance suite.

Installing these tools does not add V4L2 Request support to FFmpeg or prove
that a browser or media server uses hardware acceleration automatically.
Start a new login shell to receive the configured plugin search path. Example
for a compatible H.264 MP4 file, decoded without a display:

```sh
gst-launch-1.0 filesrc location=video.mp4 ! qtdemux ! h264parse \
  ! v4l2slvideo0h264dec ! fakesink sync=false
```

`sensors.jsonl` records one-second samples of every exposed hwmon input,
thermal zones, cooling states, CPU/GPU clocks, SD counters, Ethernet counters,
CPU/VM counters and memory/I/O pressure. No supply-voltage or wall-power sensor
is exposed. The board has no attached USB peripherals, HDMI is disconnected,
and there is no physical audio loopback. Root ALSA playback of one second of
silent stereo 48 kHz PCM succeeds on both Analog and SPDIF (`audio.txt`),
exercising their playback/DMA paths. The SSH user's unprivileged ALSA
enumeration finds no cards; persistent audio permissions were not changed.
USB ports, HDMI output and audio signal fidelity have not been electrically
validated. No destructive raw-device writes were used.

## Final switched-system results

Both builds and activation previews passed, both switches completed, and the
system profile matches the running generation. The booted and configured
kernel images are identical. `final-health.txt` confirms LZ4 zram, `noatime`,
the configured writeback/Nix limits, retained governor/scheduler/read-ahead,
active networking and SSH, and zero failed system units. Existing boot-time
eMMC, module-signature and LED-probe warnings were already present in the
initial inventory; this work did not introduce them.

| Final test | Result |
| --- | ---: |
| CPU, one-thread median | 657.17 events/s |
| CPU, four-thread median | 2119.36 events/s |
| SD large-block direct read | 22.32 MiB/s |
| SD direct write | 14.78 MiB/s |
| Software H.264 720p encode, x264 ultrafast | 150 frames in 3.967 s |
| Software H.264 720p decode to null | 150 frames in 1.149 s |
| sysbench read, 64 MiB per thread, four threads | 1501.54 MiB/s |
| sysbench write, 64 MiB per thread, four threads | 1823.73 MiB/s |
| OpenSSL AES-128-GCM, 16 KiB blocks | 582.96 MB/s (decimal) |
| OpenSSL SHA-256, 16 KiB blocks | 542.94 MB/s (decimal) |
| Sensor samples / maximum CPU cooling state | 1318 / 0 |
| Temperature range during logging | 44.545–67.692 C |

The original and final `run.sh` memory tests use sysbench's small default
buffer and mostly measure cache behavior; the separate 64 MiB tests use a
working set larger than cache. These are synthetic bandwidth measurements,
not a complete memory fault test. Crypto tests use the existing OpenSSL
runtime CPU dispatch; no compiler rebuild or feature override was needed.

Raw CPU and large-block storage throughput did not establish a broad speedup.
The demonstrated benefits are usable hardware decoder tooling and successful
operation under bounded memory pressure. Writeback limits, noatime and Nix
resource budgets are configuration/resource improvements; their impact on
interactive latency and SD endurance has not been measured in a long-running
application workload. `tuned/` contains the complete final benchmark pass.

## Reproducing tests

The scripts reference the tool versions fetched into this machine's Nix store;
they are diagnostic artifacts, not portable package definitions. Do not run
benchmark scripts concurrently with builds. `compare.sh` requires passwordless
sudo for temporary sysfs changes and restores the original scheduler/governor
on exit. Its temperature gate stops new CPU tests at 68 C. The kernel's first
thermal trip is 70 C; thermal protection stays enabled.

```sh
python3 benchmarks/rock64/sensors.py > benchmarks/rock64/sensors.jsonl
bash benchmarks/rock64/run.sh baseline
bash benchmarks/rock64/compare.sh
bash benchmarks/rock64/media.sh
bash benchmarks/rock64/codecs.sh
bash benchmarks/rock64/verify-h264.sh
bash benchmarks/rock64/readahead.sh
bash benchmarks/rock64/memory-crypto.sh
python3 benchmarks/rock64/summarize.py > benchmarks/rock64/metrics.json
```

Run the memory-pressure test only inside a bounded cgroup:

```sh
sudo systemd-run --wait --pipe --collect \
  -p MemoryMax=192M -p MemorySwapMax=512M -p RuntimeMaxSec=60 \
  "$(command -v python3)" "$PWD/benchmarks/rock64/memory-pressure.py"
```

This test touches and verifies 384 MiB of deliberately compressible data under
a 192 MiB RAM limit; its compression ratio does not represent arbitrary data.
The test passed in 9.332 seconds, peaking at 192 MiB resident memory and
209.6 MiB of swap. Around 207 MiB of swapped page data used about 7 MiB of
zram allocator memory at the recorded checkpoint. Systemd's I/O accounting
includes zram I/O and must not be read as equivalent SD-card writes.

## Build, activation, and rollback

Results of build planning, activation, and post-switch checks are kept beside
the benchmark logs. `original-system.txt` records the system before this work.
Rollback using the recorded store path's `bin/switch-to-configuration switch`
and reset `/nix/var/nix/profiles/system` to that path to make rollback persistent.
The original system is retained by a dedicated Nix garbage-collector root.
`rollback.sh` performs both rollback steps. Two build/switch iterations were
needed: the second fixes the multi-output GStreamer package path to reference
`gstreamer.out` for the core plugins. Fresh-environment discovery and the
byte-for-byte frame checks pass with the final configuration.

## References

- [GStreamer stateless V4L2 codecs](https://gstreamer.freedesktop.org/documentation/v4l2codecs/index.html)
- [Kernel CPU frequency scaling](https://docs.kernel.org/admin-guide/pm/cpufreq.html)
- [Kernel zram documentation](https://docs.kernel.org/admin-guide/blockdev/zram.html)
- [PINE64 mainline hardware decoding](https://pine64.org/documentation/General/Mainline_Hardware_Decoding/)
