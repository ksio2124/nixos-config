#!/usr/bin/env bash
set -euo pipefail
label=${1:?label required}
out="$(dirname "$0")/$label"
mkdir -p "$out"
sysbench=(/nix/store/*-sysbench-1.0.20/bin/sysbench)
fio=(/nix/store/*-fio-3.42/bin/fio)
date -Is > "$out/start.txt"
for threads in 1 4; do
  for trial in 1 2 3; do
    if (( $(cat /sys/class/thermal/thermal_zone0/temp) >= 68000 )); then
      echo 'Stopped: temperature reached the 68 C test limit.' >&2
      exit 1
    fi
    "${sysbench[0]}" cpu --threads="$threads" --time=10 --cpu-max-prime=10000 run > "$out/cpu-$threads-$trial.txt"
  done
done
"${sysbench[0]}" memory --threads=4 --time=10 --memory-total-size=1000G run > "$out/memory.txt"
# A private regular file; never issue writes to a raw device.
tmp=$(mktemp /var/tmp/rock64-fio.XXXXXX)
trap 'rm -f "$tmp"' EXIT
"${fio[0]}" --name=prepare --filename="$tmp" --size=128M --rw=write --bs=1M --direct=1 --end_fsync=1 --output-format=json > "$out/io-write.json"
for rw in read randread; do
  "${fio[0]}" --name="$rw" --filename="$tmp" --size=128M --rw="$rw" --bs=4k --direct=1 --ioengine=libaio --iodepth=16 --runtime=10 --time_based --readonly --output-format=json > "$out/io-$rw.json"
done
"${fio[0]}" --name=sequential --filename="$tmp" --size=128M --rw=read --bs=1M --direct=1 --ioengine=libaio --iodepth=4 --runtime=10 --time_based --readonly --output-format=json > "$out/io-sequential.json"
ffmpeg -hide_banner -benchmark -f lavfi -i testsrc2=size=1280x720:rate=30 -t 5 -c:v libx264 -preset ultrafast -threads 4 -y "$out/sample.mp4" > "$out/encode.txt" 2>&1
ffmpeg -hide_banner -benchmark -threads 4 -i "$out/sample.mp4" -f null - > "$out/decode.txt" 2>&1
date -Is > "$out/end.txt"
