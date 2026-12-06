#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
export GST_PLUGIN_PATH=/nix/store/yzsm4ll70xn9f7ky3vgpay1cfi3cjd02-gstreamer-1.28.7/lib/gstreamer-1.0:/nix/store/55m3rzp81ypqz78k3hnld3zc06s8fpdh-gst-plugins-bad-1.28.7/lib/gstreamer-1.0:/nix/store/101m6fszwf55178sqzx3akv31rgcy98y-gst-plugins-good-1.28.7/lib/gstreamer-1.0:/nix/store/17rrzgxnw496qi9mvxyd46wn0qxmjr8l-gst-plugins-base-1.28.7/lib/gstreamer-1.0
gst=/nix/store/3prz857f3bmdxzsz5p3g0aky3i40pdr2-gstreamer-1.28.7-bin/bin/gst-launch-1.0
tmp=$(mktemp -d /var/tmp/rock64-codecs.XXXXXX)
trap 'rm -rf "$tmp"' EXIT
for codec in vp8 vp9 mpeg2; do
  case "$codec" in
    vp8) opts=(-c:v libvpx -deadline realtime -cpu-used 8); parser=();;
    vp9) opts=(-c:v libvpx-vp9 -deadline realtime -cpu-used 8); parser=(vp9parse '!');;
    mpeg2) opts=(-c:v mpeg2video); parser=(mpegvideoparse '!');;
  esac
  ffmpeg -hide_banner -benchmark -f lavfi -i testsrc2=size=640x360:rate=30 -t 1 "${opts[@]}" -threads 4 -y "$tmp/$codec.mkv" > "benchmarks/rock64/$codec-encode.txt" 2>&1
  /run/current-system/sw/bin/time -v "$gst" -v filesrc location="$tmp/$codec.mkv" ! matroskademux ! "${parser[@]}" "v4l2sl${codec}dec" ! fakesink sync=false > "benchmarks/rock64/$codec-hardware.txt" 2>&1
done
