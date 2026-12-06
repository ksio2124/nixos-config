# Immich single-ingress cutover and rollback

Stage 1 serves Immich through host nginx on Themis while retaining the container's public IPv6 ingress. The target is a DNS-only `immich.ksio2124.com` CNAME to the dual-stack apex `ksio2124.com`. The host apex DDNS updater continues to track WAN address changes. Host nginx terminates TLS and proxies to `http://[fdcf:4b47:cf30::13]:2283`. LAN Unbound records continue to point clients to the host independently of public DNS.

The preparation change adds a Stage 1 Nix check and a read-only verifier. The following cutover, activation, and cleanup steps require separate approval.

## Stage 1 readiness

1. Resolve the Cloudflare DDNS token errors (including 9109) using the existing sops secret. Confirm successful, uncached Cloudflare checks for both apex record types in the current daemon invocation and confirm the current apex A and AAAA independently against the WAN addresses. An active unit, cached results, and a matching DNS snapshot alone do not establish an updater that can handle the next address change.
2. Reconcile the Cloudflare DNS inventory and state with the operator who owns OpenTofu. The separate inventory was previously identified on branch `openclaw-vm-tls-and-model` with `immich_a` and `immich_aaaa`. Verify its current location and ownership. Prevent concurrent DNS applies. Record the existing DNS-only records, their actual TTLs and current destinations, and the current Themis generation for recovery.
3. On Themis as root, run `bash scripts/verify-immich-single-ingress.sh --stage pre-cutover`. The verifier needs Python 3 and curl on the caller and root access for host and container checks, either locally or using `--ssh` with the existing strictly verified host key. Its host-local TLS probes use SNI and validate the certificate and Immich ping.
4. Before cutover, establish the current globally reachable IPv6 address assigned to the Immich container and compare it with the public Immich AAAA record. From a known off-LAN IPv6 client, probe that exact address with Immich's hostname and verify the TLS certificate and API ping; correlate the request with the container nginx access log. Stop if addresses differ, the fallback is unreachable, or the evidence is missing. The pre-cutover verifier returns exit 3 when automated checks pass because it cannot establish this external evidence.
5. From a known off-LAN IPv6 client, verify the host route before cutover. Use the current Themis WAN IPv6 in the following command and a unique probe value. Confirm the expected address, HTTP 200 and `{"res":"pong"}`, and match the request and IPv6 source in the host nginx access log. A probe from Themis, the LAN or a VPN reaching the LAN cannot establish external reachability.

   ```sh
   curl -q -6 --noproxy '*' --fail --silent --show-error --max-time 15 \
     --resolve "immich.ksio2124.com:443:[$THEMIS_WAN_IPV6]" \
     --write-out '\n%{remote_ip} %{http_code}\n' \
     "https://immich.ksio2124.com/api/server/ping?ingress_probe=$PROBE_ID"
   ```

## Stage 2 cutover

All verifier modes return exit 3 when automated checks pass and manual evidence remains required. Exit 1 indicates a failed check.

1. Prepare, check, and build the Stage 2 generation before the change window. Remove Immich from the host DDNS domain lists, retain apex management and container nginx/ACME/firewall rules, and update the Nix check to require Immich's absence from all three DDNS lists. Stage a reviewed DNS inventory change for a DNS-only CNAME to `ksio2124.com`. Ensure the plan is limited to the intended records.
2. Start the coordinated window with current authoritative Immich A and apex A/AAAA, healthy DDNS, and the rollback data at hand. Activate the approved Stage 2 generation. Confirm the old updater process has exited and the running DDNS invocation manages both apex families with Immich absent from its effective domain lists. Only then replace the direct Immich A and AAAA with the CNAME through the coordinated DNS inventory change. The old updater can race a CNAME change, and an Immich A record becomes unmanaged during the interval between the updater change and the CNAME.
3. Keep that unmanaged interval short. Recheck the active WAN addresses and authoritative apex and Immich records immediately before applying DNS. If the WAN changes, the records drift, or the inventory apply partially fails, stop and reconcile the authoritative record set and current WAN addresses before proceeding or rolling back. Keep the container fallback in service throughout the window. Check every authoritative nameserver for the replacement and record when the last one stops serving the prior records.
4. Run `bash scripts/verify-immich-single-ingress.sh --stage stage2-post-cutover` once the public resolver sees the CNAME. Repeat the off-LAN test with a fresh probe ID and without `--resolve` so it exercises public DNS. Require the current Themis WAN IPv6, the expected ping, and the matching host log record. Repeat with `-4` from an external client and confirm the WAN IPv4 result. Check LAN resolution via Unbound and verify the apex updater remains healthy.

### Stage 2 rollback

Restore direct DNS records and reconcile the inventory/state first. Use the current host WAN IPv4 and the verified current container IPv6 for the former fallback, accounting for any intervening address changes. Wait until the authoritative servers show the restored records and no CNAME. Only then activate the generation that restores per-service DDNS. Confirm that both endpoints work during resolver cache convergence.

## Stage 3 drain and cleanup

Keep Stage 3 separate. Begin the observation window at authoritative convergence and wait at least the longest previously published Immich A or AAAA TTL, then observe a full additional window that covers normal external client use and any known resolver or application cache extensions. Restart the quiet-window clock on any late external request to the container. Repeat the Stage 2 external IPv6 DNS and host log check near the end of the window.

Run `bash scripts/verify-immich-single-ingress.sh --stage stage3-drain` to capture the container's 80/443 TCP socket snapshot. Check it again immediately before approved cleanup. Review container nginx access logs across the entire quiet window, including rotated logs, for any requests still reaching the old ingress. Confirm logging covers those requests and spans the window. A short tail, missing log coverage, or zero open sockets at one instant cannot establish drain. Defer cleanup if active sockets, late client requests, or missing evidence remain.

Remove container nginx, its ACME configuration and the explicit 80/443 firewall rules, preserving Immich's backend port 2283. Update the Nix check for the new stage, build on Themis, and activate only with approval. To roll back Stage 3, reactivate the previous Themis generation with the container fallback and confirm its service and certificate have recovered.
