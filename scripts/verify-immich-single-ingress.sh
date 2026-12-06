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
  stage3-drain        Verify container nginx IPv6 fallback has drained before Stage 3 cleanup

Options:
  --ssh USER@HOST     Run host/container checks on remote themis over SSH
  --ssh-opts "OPTS"   Additional options passed to ssh (e.g. "-F /dev/null -o ...")
  -h, --help          Show this help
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
  curl -fsS --max-time 8 \
    "https://cloudflare-dns.com/dns-query?name=${name}&type=${rtype}" \
    -H "accept: application/dns-json"
}

json_answers() {
  local json="$1"
  local want_type="$2"
  if command -v python3 >/dev/null 2>&1; then
    python3 -c '
import json, sys
want = int(sys.argv[1])
data = json.load(sys.stdin)
for ans in data.get("Answer", []):
    if ans.get("type") == want:
        print(ans.get("data", ""))
' "$want_type" <<<"$json"
  else
    printf '%s\n' "$json"
  fi
}

echo "=== Immich Single-Ingress Verification (stage=${STAGE}) ==="

echo "--- 1. Public DNS (1.1.1.1 DoH) ---"
apex_a_json="$(doh_query ksio2124.com A)"
apex_aaaa_json="$(doh_query ksio2124.com AAAA)"
immich_a_json="$(doh_query immich.ksio2124.com A)"
immich_aaaa_json="$(doh_query immich.ksio2124.com AAAA)"
immich_cname_json="$(doh_query immich.ksio2124.com CNAME)"

apex_a="$(json_answers "$apex_a_json" 1 | tr '\n' ' ' | sed 's/ $//')"
apex_aaaa="$(json_answers "$apex_aaaa_json" 28 | tr '\n' ' ' | sed 's/ $//')"
immich_a="$(json_answers "$immich_a_json" 1 | tr '\n' ' ' | sed 's/ $//')"
immich_aaaa="$(json_answers "$immich_aaaa_json" 28 | tr '\n' ' ' | sed 's/ $//')"
immich_cname="$(json_answers "$immich_cname_json" 5 | tr '\n' ' ' | sed 's/ $//')"

printf '  ksio2124.com A: %s\n' "${apex_a:-<none>}"
printf '  ksio2124.com AAAA: %s\n' "${apex_aaaa:-<none>}"
printf '  immich.ksio2124.com CNAME: %s\n' "${immich_cname:-<none>}"
printf '  immich.ksio2124.com A: %s\n' "${immich_a:-<none>}"
printf '  immich.ksio2124.com AAAA: %s\n' "${immich_aaaa:-<none>}"

if [[ -n "$apex_a" && -n "$apex_aaaa" ]]; then
  pass "Apex ksio2124.com publishes both A and AAAA"
else
  fail "Apex ksio2124.com is missing A or AAAA"
fi

if [[ "$STAGE" == "pre-cutover" ]]; then
  if [[ -z "$immich_cname" && -n "$immich_a" && -n "$immich_aaaa" ]]; then
    warn "Public DNS is still pre-cutover (immich A + AAAA exist; not yet CNAME -> ksio2124.com)"
  elif [[ "$immich_cname" == "ksio2124.com." || "$immich_cname" == "ksio2124.com" ]]; then
    pass "Public DNS already shows immich CNAME -> ksio2124.com"
  else
    warn "Unexpected pre-cutover DNS state for immich.ksio2124.com"
  fi
else
  if [[ "$immich_cname" == "ksio2124.com." || "$immich_cname" == "ksio2124.com" ]]; then
    pass "immich.ksio2124.com CNAME points to ksio2124.com"
  else
    fail "immich.ksio2124.com CNAME does not point to ksio2124.com"
  fi
fi

echo "--- 2. Host & Container Checks on themis ---"
remote_out="$(run_on_themis <<'REMOTE_EOF'
set -euo pipefail
wan_v4="$(ip -4 -o addr show dev wan | awk '{print $4}' | cut -d/ -f1 | head -n1)"
wan_v6="$(ip -6 -o addr show dev wan scope global | awk '{print $4}' | cut -d/ -f1 | head -n1)"
echo "GEN=$(readlink -f /run/current-system)"
echo "WAN_V4=${wan_v4}"
echo "WAN_V6=${wan_v6}"
echo "NGINX_ACTIVE=$(systemctl is-active nginx || true)"
echo "UNBOUND_ACTIVE=$(systemctl is-active unbound || true)"
echo "DDNS_ACTIVE=$(systemctl is-active cloudflare-ddns || true)"
echo "DDNS_AUTH_ERRS=$(journalctl -u cloudflare-ddns --since '15 minutes ago' --no-pager 2>/dev/null | grep -c 'Invalid access token' || true)"
echo "IMMICH_CONTAINER_ACTIVE=$(systemctl is-active container@immich || true)"
echo "IMMICH_SERVER_ACTIVE=$(nixos-container run immich -- systemctl is-active immich-server || true)"
echo "IMMICH_NGINX_ACTIVE=$(nixos-container run immich -- systemctl is-active nginx || true)"
echo "HOST_V4_CODE=$(curl -s -o /dev/null -w '%{http_code}' -4 --resolve "immich.ksio2124.com:443:${wan_v4}" https://immich.ksio2124.com/api/server/ping || echo 000)"
echo "HOST_V6_CODE=$(curl -s -o /dev/null -w '%{http_code}' -6 --resolve "immich.ksio2124.com:443:${wan_v6}" https://immich.ksio2124.com/api/server/ping || echo 000)"
echo "HOST_V6_REDIR=$(curl -s -o /dev/null -w '%{http_code}' -6 --resolve "immich.ksio2124.com:80:${wan_v6}" http://immich.ksio2124.com/api/server/ping || echo 000)"
echo "CONTAINER_ESTABLISHED=$(nixos-container run immich -- ss -H -tn state established '( sport = :443 or sport = :80 )' | wc -l)"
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
ddns_auth_errs="$(get_kv DDNS_AUTH_ERRS)"
container_active="$(get_kv IMMICH_CONTAINER_ACTIVE)"
immich_srv_active="$(get_kv IMMICH_SERVER_ACTIVE)"
immich_nginx_active="$(get_kv IMMICH_NGINX_ACTIVE)"
host_v4_code="$(get_kv HOST_V4_CODE)"
host_v6_code="$(get_kv HOST_V6_CODE)"
host_v6_redir="$(get_kv HOST_V6_REDIR)"
container_est="$(get_kv CONTAINER_ESTABLISHED)"

printf '  current-system: %s\n' "$gen"
printf '  wan IPv4=%s IPv6=%s\n' "$wan_v4" "$wan_v6"

check_eq "$nginx_active" "active" "themis nginx is active" "themis nginx is $nginx_active"
check_eq "$unbound_active" "active" "themis unbound is active" "themis unbound is $unbound_active"
check_eq "$container_active" "active" "container@immich is active" "container@immich is $container_active"
check_eq "$immich_srv_active" "active" "immich-server inside container is active" "immich-server inside container is $immich_srv_active"

check_eq "$host_v4_code" "200" "Host nginx serves verified TLS over WAN IPv4 ($wan_v4 -> HTTP $host_v4_code)" "Host nginx WAN IPv4 check returned HTTP $host_v4_code"
check_eq "$host_v6_code" "200" "Host nginx serves verified TLS over WAN IPv6 ($wan_v6 -> HTTP $host_v6_code)" "Host nginx WAN IPv6 check returned HTTP $host_v6_code"
check_eq "$host_v6_redir" "301" "Host nginx HTTP->HTTPS redirect works over WAN IPv6 (HTTP $host_v6_redir)" "Host nginx WAN IPv6 HTTP redirect returned HTTP $host_v6_redir"

if [[ "$ddns_active" == "active" && "${ddns_auth_errs:-0}" == "0" ]]; then
  pass "themis cloudflare-ddns is active with no recent auth errors"
elif [[ "$STAGE" == "pre-cutover" ]]; then
  warn "themis cloudflare-ddns has ${ddns_auth_errs} 'Invalid access token' errors in the last 15m (blocker before Stage 2 apex-CNAME reliance)"
else
  fail "themis cloudflare-ddns has ${ddns_auth_errs} 'Invalid access token' errors in the last 15m"
fi

if [[ "$STAGE" == "stage3-drain" ]]; then
  if [[ "${container_est:-1}" == "0" ]]; then
    pass "Container nginx has 0 established 80/443 connections"
  else
    fail "Container nginx still has ${container_est} established 80/443 connections"
  fi
else
  printf '  container nginx=%s (established 80/443 sockets=%s)\n' "$immich_nginx_active" "$container_est"
fi

printf '\nSummary: %d passed, %d warnings, %d failed\n' "$pass_count" "$warn_count" "$fail_count"
if (( fail_count > 0 )); then
  exit 1
fi
