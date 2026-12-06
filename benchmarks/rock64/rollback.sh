#!/usr/bin/env bash
set -euo pipefail
previous=$(cat "$(dirname "$0")/original-system.txt")
sudo -n nix-env --profile /nix/var/nix/profiles/system --set "$previous"
sudo -n "$previous/bin/switch-to-configuration" switch
