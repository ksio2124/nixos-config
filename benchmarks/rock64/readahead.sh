#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
fio=(/nix/store/*-fio-3.42/bin/fio)
setting=/sys/block/mmcblk0/queue/read_ahead_kb
original=$(cat "$setting")
tmp=$(mktemp /var/tmp/rock64-readahead.XXXXXX)
restore() {
  echo "$original" | sudo -n tee "$setting" >/dev/null
  rm -f "$tmp"
}
trap restore EXIT
mkdir -p benchmarks/rock64/readahead
"${fio[0]}" --name=prepare --filename="$tmp" --size=128M --rw=write --bs=1M --direct=1 --end_fsync=1 --output-format=json > benchmarks/rock64/readahead/prepare.json
for trial in 1 2 3; do
  for kb in 128 512 2048; do
    echo "$kb" | sudo -n tee "$setting" >/dev/null
    # Invalidate this private file's cache, then read it exactly once.
    # No global cache drops and no repeated warm-cache streaming passes.
    "${fio[0]}" --name=stream --filename="$tmp" --size=128M --io_size=128M --rw=read --bs=1M --direct=0 --invalidate=1 --ioengine=psync --readonly --output-format=json > "benchmarks/rock64/readahead/$kb-$trial.json"
  done
done
