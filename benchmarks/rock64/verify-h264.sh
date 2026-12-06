#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
tmp=$(mktemp -d /dev/shm/rock64-frames.XXXXXX)
trap 'rm -rf "$tmp"' EXIT
ffmpeg -hide_banner -loglevel error -i benchmarks/rock64/baseline/sample.mp4 -frames:v 2 -c:v copy "$tmp/short.mp4"
ffmpeg -hide_banner -loglevel error -i "$tmp/short.mp4" -pix_fmt yuv420p -f rawvideo "$tmp/reference.yuv"
for decoder in v4l2slh264dec v4l2slvideo0h264dec; do
  gst-launch-1.0 -q filesrc location="$tmp/short.mp4" ! qtdemux ! h264parse ! "$decoder" ! videoconvert ! video/x-raw,format=I420 ! filesink location="$tmp/$decoder.yuv"
  cmp "$tmp/reference.yuv" "$tmp/$decoder.yuv"
  echo "$decoder: two decoded frames match software byte-for-byte"
done
