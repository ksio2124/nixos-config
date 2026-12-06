#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
sysbench=(/nix/store/*-sysbench-1.0.20/bin/sysbench)
fio=(/nix/store/*-fio-3.42/bin/fio)
governor=/sys/devices/system/cpu/cpufreq/policy0/scaling_governor
scheduler=/sys/block/mmcblk0/queue/scheduler
restore() {
  echo schedutil | sudo -n tee "$governor" >/dev/null
  echo mq-deadline | sudo -n tee "$scheduler" >/dev/null
  rm -f "${tmp:-/var/tmp/rock64-no-file}"
}
trap restore EXIT
check_temperature() {
  if (( $(cat /sys/class/thermal/thermal_zone0/temp) >= 68000 )); then
    echo 'Stopped: temperature reached the 68 C test limit.' >&2
    exit 1
  fi
}
mkdir -p benchmarks/rock64/comparison
# Alternate governors between trials to limit ordering and heat bias.
if [[ ${1:-all} != io-only ]]; then
for trial in 1 2 3; do
  for gov in schedutil performance ondemand; do
    echo "$gov" | sudo -n tee "$governor" >/dev/null
    for threads in 1 4; do
      check_temperature
      "${sysbench[0]}" cpu --threads="$threads" --time=8 run > "benchmarks/rock64/comparison/$gov-$threads-$trial.txt"
    done
  done
done
fi
tmp=$(mktemp /var/tmp/rock64-schedulers.XXXXXX)
"${fio[0]}" --name=prepare --filename="$tmp" --size=128M --rw=write --bs=1M --direct=1 --end_fsync=1 --output-format=json > benchmarks/rock64/comparison/prepare.json
for trial in 1 2 3; do
  for sched in mq-deadline none kyber; do
    echo "$sched" | sudo -n tee "$scheduler" >/dev/null
    for rw in read randread; do
      "${fio[0]}" --name="$rw" --filename="$tmp" --size=128M --rw="$rw" --bs=4k --direct=1 --ioengine=libaio --iodepth=16 --runtime=5 --time_based --readonly --output-format=json > "benchmarks/rock64/comparison/$sched-$rw-$trial.json"
    done
  done
done
