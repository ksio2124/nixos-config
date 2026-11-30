#!/usr/bin/env bash
# Run with bash scripts/check-nix.sh FILE.nix ... inside nix develop.
set -euo pipefail
if (( $# == 0 )); then
  echo "Usage: bash scripts/check-nix.sh FILE.nix ..." >&2
  exit 2
fi
for tool in nix-instantiate alejandra statix deadnix; do
  command -v "$tool" >/dev/null || { echo "Missing $tool; enter the flake dev shell." >&2; exit 2; }
done
for file in "$@"; do
  [[ -f "$file" && "$file" == *.nix && "$file" != -* ]] || { echo "Invalid Nix file: $file" >&2; exit 2; }
  nix-instantiate --parse "$file" >/dev/null
  alejandra --check "$file"
  statix check "$file"
  deadnix --fail "$file"
done
git diff --check
