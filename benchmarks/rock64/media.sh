#!/usr/bin/env bash
set -u
cd "$(dirname "$0")/../.."
export GST_PLUGIN_PATH=/nix/store/yzsm4ll70xn9f7ky3vgpay1cfi3cjd02-gstreamer-1.28.7/lib/gstreamer-1.0:/nix/store/55m3rzp81ypqz78k3hnld3zc06s8fpdh-gst-plugins-bad-1.28.7/lib/gstreamer-1.0:/nix/store/101m6fszwf55178sqzx3akv31rgcy98y-gst-plugins-good-1.28.7/lib/gstreamer-1.0:/nix/store/17rrzgxnw496qi9mvxyd46wn0qxmjr8l-gst-plugins-base-1.28.7/lib/gstreamer-1.0
gst=/nix/store/3prz857f3bmdxzsz5p3g0aky3i40pdr2-gstreamer-1.28.7-bin/bin/gst-launch-1.0
for decoder in v4l2slh264dec v4l2slvideo0h264dec; do
  /run/current-system/sw/bin/time -v "$gst" -v filesrc location=benchmarks/rock64/baseline/sample.mp4 ! qtdemux ! h264parse ! "$decoder" ! fakesink sync=false > "benchmarks/rock64/$decoder.txt" 2>&1
done
ffmpeg -hide_banner -c:v h264_v4l2m2m -i benchmarks/rock64/baseline/sample.mp4 -f null - > benchmarks/rock64/ffmpeg-hardware-decode.txt 2>&1
ffmpeg -hide_banner -f lavfi -i testsrc2=size=1280x720:rate=30 -t 1 -c:v h264_v4l2m2m -f null - > benchmarks/rock64/ffmpeg-hardware-encode.txt 2>&1
timeout 35 /nix/store/vh5d80a2abwgbmy9mzag4dk0szcih1lg-glmark2-2023.01/bin/glmark2-es2-gbm --off-screen --size 800x600 -b build:duration=10 -b texture:duration=10 > benchmarks/rock64/gpu.txt 2>&1
