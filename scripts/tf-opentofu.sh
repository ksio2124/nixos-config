#!/usr/bin/env bash
# Convenience wrapper for running OpenTofu against Cloudflare via sops-nix secrets.
#
# Usage: source scripts/tf-opentofu.sh   # then run tofu plan/apply
#        scripts/tf-opentofu.sh tofu plan
#
# It exports TF_VAR_cloudflare_api_token from the sops-nix decrypted secret path
# if present; otherwise it expects CLOUDFLARE_API_TOKEN / TF_VAR_cloudflare_api_token
# to already be set in your environment.
#
# OpenTofu is a free (MPL 2.0) drop-in replacement for Terraform. Binary: `tofu`.

set -euo pipefail

SECRET_PATH="${HOME}/.config/sops-nix/secrets/cloudflare/api_token"

export_cloudflare_token() {
  if [[ -f "${SECRET_PATH}" && -s "${SECRET_PATH}" ]]; then
    export TF_VAR_cloudflare_api_token="$(cat "${SECRET_PATH}")"
  fi
}

export_cloudflare_token

# If no token was resolved, print a hint but don't fail (env may still provide it).
if [[ -z "${TF_VAR_cloudflare_api_token:-}" && -z "${CLOUDFLARE_API_TOKEN:-}" ]]; then
  echo "No Cloudflare API token found." >&2
  echo "  Set it via: export TF_VAR_cloudflare_api_token=\"<token>\"" >&2
  echo "  Or decrypt via sops at: ${SECRET_PATH}" >&2
fi

# Run the remainder of the command line (e.g. tofu plan/apply) if provided.
if [[ $# -gt 0 ]]; then
  exec "$@"
fi