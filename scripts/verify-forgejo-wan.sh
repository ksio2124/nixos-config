#!/usr/bin/env bash
# Run from a genuinely independent WAN network, not Themis or its LAN/VPN.
set -euo pipefail
host=forgejo.ksio2124.com
usage() { echo "Usage: bash $0 --family 4|6 [--resolve ADDRESS]" >&2; exit 2; }
family= address=
while (($#)); do
  case "$1" in
    --family) (($# >= 2)) || usage; family=$2; shift 2 ;;
    --resolve) (($# >= 2)) || usage; address=$2; shift 2 ;;
    *) usage ;;
  esac
done
[[ "$family" == 4 || "$family" == 6 ]] || usage
for tool in curl python3; do command -v "$tool" >/dev/null || { echo "Missing $tool" >&2; exit 2; }; done
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
args=("-$family" --noproxy '*' --silent --show-error --fail --max-time 30)
if [[ -n "$address" ]]; then
  [[ "$family" == 6 ]] && address="[$address]"
  args+=(--resolve "$host:443:$address")
fi
probe="forgejo-wan-$(date -u +%Y%m%dT%H%M%SZ)-$$"
echo "Probe $probe (IPv$family); run only from an independent WAN network."
if [[ -z "$address" ]]; then
  echo 'Checking public CNAME with Cloudflare DNS-over-HTTPS:'
  curl "${args[@]}" -H 'accept: application/dns-json' "https://cloudflare-dns.com/dns-query?name=$host&type=CNAME" > "$tmp/dns.json"
  python3 - "$tmp/dns.json" "$host" <<'PY'
import json, sys
with open(sys.argv[1], encoding='utf-8') as f:
    obj = json.load(f)
answers = obj.get('Answer', [])
if obj.get('Status') != 0 or not any(a.get('type') == 5 and a.get('name', '').rstrip('.').lower() == sys.argv[2] and a.get('data', '').rstrip('.').lower() == 'ksio2124.com' for a in answers):
    sys.exit('FAIL: public DNS did not return the expected CNAME')
print('PASS: CNAME points to ksio2124.com')
PY
fi
curl "${args[@]}" -H "X-Forgejo-Probe: $probe" -o "$tmp/version.json" -w 'TLS verified; remote IP: %{remote_ip}; HTTP: %{http_code}\n' "https://$host/api/v1/version"
python3 - "$tmp/version.json" <<'PY'
import json, sys
with open(sys.argv[1], encoding='utf-8') as f:
    obj = json.load(f)
if not isinstance(obj, dict) or not isinstance(obj.get('version'), str) or not obj['version']:
    sys.exit('FAIL: unexpected version response')
print('PASS: forge application version endpoint responded')
PY
echo 'Correlate the probe time and source IP with Themis nginx access logs; a local run is not WAN proof.'
