#!/usr/bin/env bash
# Read-only verification helper for Immich single-ingress staged migration.
# Does not modify DNS, Cloudflare, secrets, Nix files, or systemd state.
set -euo pipefail

STAGE="pre-cutover"
SSH_TARGET=""
SSH_OPTS=""

usage() {
  cat <<'EOF'
Usage: scripts/verify-immich-single-ingress.sh [--stage STAGE] [--ssh USER@HOST] [--ssh-opts "OPTS"]

Stages:
  pre-cutover         Verify Stage 1 health + report Stage 2 blockers (default)
  stage2-post-cutover Verify CNAME-to-apex DNS cutover, host dual-stack serving, and DDNS state
  stage3-drain        Check the container socket snapshot (see runbook for the drain gate)

Options:
  --ssh USER@HOST     Run host/container checks on remote themis over SSH
  --ssh-opts "OPTS"   Additional options passed to ssh (e.g. "-F /dev/null -o ...")
  -h, --help          Show this help

Exit 3 means automated checks passed and the runbook still requires manual evidence.
EOF
}

while (( $# > 0 )); do
  case "$1" in
    --stage)
      STAGE="${2:?missing stage argument}"
      shift 2
      ;;
    --ssh)
      SSH_TARGET="${2:?missing ssh target}"
      shift 2
      ;;
    --ssh-opts)
      SSH_OPTS="${2:-}"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

case "$STAGE" in
  pre-cutover|stage2-post-cutover|stage3-drain) ;;
  *)
    echo "Unsupported stage: $STAGE" >&2
    exit 2
    ;;
esac

command -v python3 >/dev/null || { echo "Python 3 is required to validate DNS responses." >&2; exit 2; }

pass_count=0
warn_count=0
fail_count=0

pass() {
  printf '[PASS] %s\n' "$*"
  pass_count=$((pass_count + 1))
}

warn() {
  printf '[WARN] %s\n' "$*"
  warn_count=$((warn_count + 1))
}

fail() {
  printf '[FAIL] %s\n' "$*" >&2
  fail_count=$((fail_count + 1))
}

check_eq() {
  local actual="$1"
  local expected="$2"
  local pass_msg="$3"
  local fail_msg="$4"
  if [[ "$actual" == "$expected" ]]; then
    pass "$pass_msg"
  else
    fail "$fail_msg"
  fi
}

run_on_themis() {
  if [[ -n "$SSH_TARGET" ]]; then
    local -a ssh_opts_arr=()
    if [[ -n "$SSH_OPTS" ]]; then
      read -r -a ssh_opts_arr <<<"$SSH_OPTS"
    fi
    ssh "${ssh_opts_arr[@]}" "$SSH_TARGET" "bash -s"
  else
    bash -s
  fi
}

doh_query() {
  local name="$1"
  local rtype="$2"
  curl -q -fsS --max-time 12 \
    "https://cloudflare-dns.com/dns-query?name=${name}&type=${rtype}" \
    -H "accept: application/dns-json"
}

json_answers() {
  local json="$1"
  local want_type="$2"
  local owner="$3"
  python3 -c '
import ipaddress, json, sys
want, owner = int(sys.argv[1]), sys.argv[2]
data = json.load(sys.stdin)
if data["Status"] != 0 or data.get("TC", False):
    sys.exit(f"Unusable DNS response for {owner}: {data}")
for ans in data.get("Answer", []):
    if ans["type"] == want and ans["name"].lower().rstrip(".") == owner:
        value = ans["data"]
        print(str(ipaddress.ip_address(value)) if want in (1, 28)
              else value.lower().rstrip("."))
' "$want_type" "$owner" <<<"$json"
}

check_address() {
  local actual="$1" expected="$2" label="$3"
  if python3 -c '
import ipaddress, sys
address = ipaddress.ip_address(sys.argv[2])
sys.exit(sys.argv[1].split() != [str(address)])
' "$actual" "$expected"; then
    pass "$label matches the current WAN address"
  else
    fail "$label does not match the current WAN address ($expected)"
  fi
}

echo "=== Immich Single-Ingress Verification (stage=${STAGE}) ==="

echo "--- 1. Public DNS (1.1.1.1 DoH) ---"
apex_a_json="$(doh_query ksio2124.com A)"
apex_aaaa_json="$(doh_query ksio2124.com AAAA)"
immich_a_json="$(doh_query immich.ksio2124.com A)"
immich_aaaa_json="$(doh_query immich.ksio2124.com AAAA)"
immich_cname_json="$(doh_query immich.ksio2124.com CNAME)"

apex_a="$(json_answers "$apex_a_json" 1 ksio2124.com)"
apex_aaaa="$(json_answers "$apex_aaaa_json" 28 ksio2124.com)"
immich_a="$(json_answers "$immich_a_json" 1 immich.ksio2124.com)"
immich_aaaa="$(json_answers "$immich_aaaa_json" 28 immich.ksio2124.com)"
immich_cname="$(json_answers "$immich_cname_json" 5 immich.ksio2124.com)"

printf '  ksio2124.com A: %s\n' "${apex_a:-<none>}"
printf '  ksio2124.com AAAA: %s\n' "${apex_aaaa:-<none>}"
printf '  immich.ksio2124.com CNAME: %s\n' "${immich_cname:-<none>}"
printf '  immich.ksio2124.com A: %s\n' "${immich_a:-<none>}"
printf '  immich.ksio2124.com AAAA: %s\n' "${immich_aaaa:-<none>}"

if [[ "$STAGE" == "pre-cutover" ]]; then
  if [[ -z "$immich_cname" && -n "$immich_a" && -n "$immich_aaaa" ]]; then
    pass "Public DNS has the Stage 1 Immich A and AAAA records"
  else
    fail "Expected direct Immich A and AAAA records at Stage 1"
  fi
else
  check_eq "$immich_cname" "ksio2124.com" \
    "Public Immich CNAME points to the apex" "Public Immich CNAME differs from the apex"
  for rrset in "$immich_a_json" "$immich_aaaa_json"; do
    check_eq "$(json_answers "$rrset" 5 immich.ksio2124.com)" "ksio2124.com" \
      "Public address response contains the apex CNAME" "Public address response lacks the apex CNAME"
  done
  check_eq "$immich_a$immich_aaaa" "" \
    "Public address responses contain no direct Immich addresses" "Unexpected direct Immich address"
fi

echo "--- 2. Host & Container Checks on themis ---"
remote_out="$(run_on_themis <<'REMOTE_EOF'
set -euo pipefail
# Select the source address the WAN would actually use, rather than the
# first assigned address (which may be deprecated or temporary).
wan_source() {
  ip "$1" route get "$2" oif wan |
    awk '{for (i = 1; i < NF; i++) if ($i == "src") {print $(i+1); exit}}'
}
wan_v4="$(wan_source -4 1.1.1.1)"
wan_v6="$(wan_source -6 2606:4700:4700::1111)"
[[ -n "$wan_v4" && -n "$wan_v6" ]]
host="immich.ksio2124.com"
ping_path="/api/server/ping"
curl_direct() {
  curl -q --noproxy '*' --connect-timeout 5 --max-time 10 -fsS "$@"
}
check_ping() {
  local body
  if body="$(curl_direct --resolve "$host:443:$1" "https://$host$ping_path")" &&
    [[ "$body" =~ ^[[:space:]]*\{[[:space:]]*\"res\"[[:space:]]*:[[:space:]]*\"pong\"[[:space:]]*\}[[:space:]]*$ ]]; then
    echo pong
  else
    echo failed
  fi
}
echo "GEN=$(readlink -f /run/current-system)"
echo "WAN_V4=${wan_v4}"
echo "WAN_V6=${wan_v6}"
echo "NGINX_ACTIVE=$(systemctl is-active nginx || true)"
echo "UNBOUND_ACTIVE=$(systemctl is-active unbound || true)"
echo "DDNS_ACTIVE=$(systemctl is-active cloudflare-ddns || true)"
invocation="$(systemctl show cloudflare-ddns -p InvocationID --value)"
[[ -n "$invocation" ]]
ddns_log="$(journalctl -u cloudflare-ddns "_SYSTEMD_INVOCATION_ID=$invocation" \
  --since '30 minutes ago' --no-pager -o cat)"
echo "DDNS_ERRORS=$(awk '/Failed to|Invalid access token|exceeded available rate limit/ {n++} END {print n+0}' <<<"$ddns_log")"
for record in A AAAA; do
  # Cached messages alone cannot establish successful Cloudflare API access.
  echo "DDNS_${record}=$(awk -v rr="$record" '
    index($0, "The " rr " records for ksio2124.com are already up to date") &&
    !index($0, "(cached)") {n++}
    END {print n+0}
  ' <<<"$ddns_log")"
done
echo "IMMICH_CONTAINER_ACTIVE=$(systemctl is-active container@immich || true)"
echo "IMMICH_SERVER_ACTIVE=$(nixos-container run immich -- systemctl is-active immich-server || true)"
echo "IMMICH_NGINX_ACTIVE=$(nixos-container run immich -- systemctl is-active nginx || true)"
echo "HOST_V4_PING=$(check_ping "$wan_v4")"
echo "HOST_V6_PING=$(check_ping "[$wan_v6]")"
echo "HOST_V6_REDIR=$(curl_direct -o /dev/null -w '%{http_code} %{redirect_url}' \
  --resolve "$host:80:[$wan_v6]" "http://$host$ping_path" || true)"
sockets="$(nixos-container run immich -- ss -H -tn '( sport = :443 or sport = :80 )')"
echo "CONTAINER_OPEN=$(awk 'NF && $1 != "TIME-WAIT" {n++} END {print n+0}' <<<"$sockets")"
REMOTE_EOF
)"

get_kv() {
  local key="$1"
  printf '%s\n' "$remote_out" | awk -F= -v k="$key" '$1 == k {print substr($0, index($0, "=") + 1); exit}'
}

gen="$(get_kv GEN)"
wan_v4="$(get_kv WAN_V4)"
wan_v6="$(get_kv WAN_V6)"
nginx_active="$(get_kv NGINX_ACTIVE)"
unbound_active="$(get_kv UNBOUND_ACTIVE)"
ddns_active="$(get_kv DDNS_ACTIVE)"
ddns_errors="$(get_kv DDNS_ERRORS)"
ddns_a="$(get_kv DDNS_A)"
ddns_aaaa="$(get_kv DDNS_AAAA)"
container_active="$(get_kv IMMICH_CONTAINER_ACTIVE)"
immich_srv_active="$(get_kv IMMICH_SERVER_ACTIVE)"
immich_nginx_active="$(get_kv IMMICH_NGINX_ACTIVE)"
host_v4_ping="$(get_kv HOST_V4_PING)"
host_v6_ping="$(get_kv HOST_V6_PING)"
host_v6_redir="$(get_kv HOST_V6_REDIR)"
container_open="$(get_kv CONTAINER_OPEN)"

printf '  current-system: %s\n' "$gen"
printf '  wan IPv4=%s IPv6=%s\n' "$wan_v4" "$wan_v6"

check_eq "$nginx_active" "active" "themis nginx is active" "themis nginx is $nginx_active"
check_eq "$unbound_active" "active" "themis unbound is active" "themis unbound is $unbound_active"
check_eq "$container_active" "active" "container@immich is active" "container@immich is $container_active"
check_eq "$immich_srv_active" "active" "immich-server inside container is active" "immich-server inside container is $immich_srv_active"

host="immich.ksio2124.com"
ping_path="/api/server/ping"
check_address "$apex_a" "$wan_v4" "Public apex A"
check_address "$apex_aaaa" "$wan_v6" "Public apex AAAA"
if [[ "$STAGE" == "pre-cutover" ]]; then
  check_address "$immich_a" "$wan_v4" "Public Immich A"
  warn "The public Immich AAAA fallback address and off-LAN reachability require the manual checks in the runbook."
else
  check_address "$(json_answers "$immich_a_json" 1 ksio2124.com)" "$wan_v4" "Public Immich CNAME target A"
  check_address "$(json_answers "$immich_aaaa_json" 28 ksio2124.com)" "$wan_v6" "Public Immich CNAME target AAAA"
  warn "Host-local probes do not establish off-LAN reachability. Complete the external client and host log checks in the runbook."
fi

check_eq "$host_v4_ping" "pong" "Host-local IPv4 TLS probe returned Immich pong" "Host-local IPv4 TLS/Immich probe failed"
check_eq "$host_v6_ping" "pong" "Host-local IPv6 TLS probe returned Immich pong" "Host-local IPv6 TLS/Immich probe failed"
check_eq "$host_v6_redir" "301 https://$host$ping_path" \
  "Host-local IPv6 redirects to the Immich HTTPS URL" "Unexpected host-local IPv6 redirect: $host_v6_redir"
check_eq "$immich_nginx_active" "active" "Container nginx fallback is active" "Container nginx fallback is $immich_nginx_active"

if [[ "$ddns_active" == "active" && "$ddns_errors" == "0" &&
      "$ddns_a" =~ ^[1-9][0-9]*$ && "$ddns_aaaa" =~ ^[1-9][0-9]*$ ]]; then
  pass "Current DDNS daemon logged uncached checks for apex A and AAAA without errors in the last 30 minutes"
else
  fail "DDNS readiness unproven (state=$ddns_active, errors=$ddns_errors, uncached apex A=$ddns_a, AAAA=$ddns_aaaa in the last 30 minutes)"
fi

if [[ "$STAGE" == "stage3-drain" ]]; then
  check_eq "$container_open" "0" "Container 80/443 socket snapshot is clear" "Container has $container_open open 80/443 sockets"
  warn "A socket snapshot does not prove drain. Complete the TTL and continuous traffic review in the runbook."
else
  printf '  container open 80/443 sockets=%s\n' "$container_open"
fi

printf '\nSummary: %d passed, %d warnings, %d failed\n' "$pass_count" "$warn_count" "$fail_count"
if (( fail_count > 0 )); then
  exit 1
fi
# Automated checks never prove the required off-LAN/manual evidence.
exit 3
