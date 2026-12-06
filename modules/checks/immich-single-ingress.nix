{self, ...}: {
  perSystem = {pkgs, ...}: let
    inherit (pkgs) lib;
    themisCfg = self.nixosConfigurations.themis.config;
    immichContainer = themisCfg.containers.immich;
    immichCfg = immichContainer.config;

    ddns = themisCfg.services.cloudflare-ddns;
    hostNginx = themisCfg.services.nginx;
    immichVhost = hostNginx.virtualHosts."immich.ksio2124.com";
    fallbackVhost = immichCfg.services.nginx.virtualHosts."immich.ksio2124.com";
    proxyCert = themisCfg.security.acme.certs."ipv4-container-proxies";
    unboundServer = themisCfg.services.unbound.settings.server;
    wanPorts = themisCfg.networking.firewall.interfaces.wan.allowedTCPPorts;
    br0Ports = themisCfg.networking.firewall.interfaces.br0.allowedTCPPorts;

    # Match the nginx module's listener precedence for this default-listener vhost.
    usesDefaultListeners =
      immichVhost.listen
      == []
      && hostNginx.defaultListen == []
      && immichVhost.listenAddresses == [];

    proxyCertDomains = [proxyCert.domain] ++ proxyCert.extraDomainNames;

    invariants = [
      {
        assertion = hostNginx.enable;
        message = "themis host nginx must be enabled for immich single-ingress";
      }
      {
        assertion =
          usesDefaultListeners
          && builtins.elem "0.0.0.0" hostNginx.defaultListenAddresses
          && builtins.elem "[::0]" hostNginx.defaultListenAddresses;
        message = "Immich host nginx must use the default wildcard listeners for IPv4 and IPv6";
      }
      {
        assertion = immichVhost.forceSSL;
        message = "themis nginx virtualHost immich.ksio2124.com must enforce HTTPS (forceSSL = true)";
      }
      {
        assertion = immichVhost.useACMEHost == "ipv4-container-proxies";
        message = "themis nginx virtualHost immich.ksio2124.com must useACMEHost = ipv4-container-proxies";
      }
      {
        assertion = immichVhost.locations."/".proxyPass == "http://[fdcf:4b47:cf30::13]:2283";
        message = "themis nginx virtualHost immich.ksio2124.com must proxy directly to immich-server on [fdcf:4b47:cf30::13]:2283";
      }
      {
        assertion = immichVhost.locations."/".proxyWebsockets;
        message = "themis nginx virtualHost immich.ksio2124.com must enable proxyWebsockets";
      }
      {
        assertion = immichVhost.locations."/".recommendedProxySettings;
        message = "themis nginx virtualHost immich.ksio2124.com must enable recommendedProxySettings";
      }
      {
        assertion = proxyCert.dnsProvider == "cloudflare" && proxyCert.dnsResolver == "1.1.1.1:53";
        message = "ACME cert ipv4-container-proxies must use cloudflare DNS-01 with dnsResolver = 1.1.1.1:53 to avoid unbound split-horizon negative caching";
      }
      {
        assertion = builtins.elem "immich.ksio2124.com" proxyCertDomains;
        message = "ACME cert ipv4-container-proxies must cover immich.ksio2124.com";
      }
      {
        assertion = builtins.elem 80 wanPorts && builtins.elem 443 wanPorts;
        message = "themis wan firewall must allow TCP 80 and 443 for dual-stack single-ingress";
      }
      {
        assertion = builtins.elem 80 br0Ports && builtins.elem 443 br0Ports;
        message = "themis br0 firewall must allow TCP 80 and 443 for LAN split-horizon access";
      }
      {
        assertion = themisCfg.services.unbound.enable;
        message = "themis unbound must be enabled for split-horizon DNS";
      }
      {
        assertion = builtins.elem ''"immich.ksio2124.com." transparent'' unboundServer.local-zone;
        message = "unbound local-zone must keep immich.ksio2124.com. transparent to allow normal resolution for unconfigured names below it";
      }
      {
        assertion =
          builtins.elem ''"immich.ksio2124.com. IN A 192.168.1.1"'' unboundServer.local-data
          && builtins.elem ''"immich.ksio2124.com. IN AAAA fdcf:4b47:cf30::1"'' unboundServer.local-data
          && builtins.elem ''"immich.home. IN AAAA fdcf:4b47:cf30::13"'' unboundServer.local-data;
        message = "unbound local-data must keep immich.ksio2124.com split-horizon A/AAAA to host and immich.home to container";
      }
      {
        assertion = ddns.enable && builtins.elem "ksio2124.com" ddns.domains;
        message = "themis cloudflare-ddns must maintain apex ksio2124.com A/AAAA updater";
      }
      {
        assertion =
          !(builtins.elem "immich.ksio2124.com" ddns.domains)
          && !(builtins.elem "immich.ksio2124.com" ddns.ip6Domains);
        message = "themis cloudflare-ddns must not manage immich.ksio2124.com AAAA directly";
      }
      {
        assertion = immichContainer.localAddress6 == "fdcf:4b47:cf30::13/64";
        message = "containers.immich must retain ULA address fdcf:4b47:cf30::13/64";
      }
      {
        assertion =
          immichCfg.services.immich.enable
          && immichCfg.services.immich.host == "::"
          && immichCfg.services.immich.port == 2283
          && immichCfg.services.immich.openFirewall;
        message = "containers.immich must run immich-server on [::]:2283 with openFirewall = true";
      }
      {
        assertion = !(immichCfg.services.cloudflare-ddns.enable or false);
        message = "containers.immich must keep container cloudflare-ddns disabled";
      }
      # This check covers the committed Stage 1 configuration. Stage 2
      # must remove the updater from the running generation before publishing
      # the CNAME, then retain the container fallback through the drain.
      {
        assertion = builtins.elem "immich.ksio2124.com" ddns.ip4Domains;
        message = "Stage 1 must keep immich.ksio2124.com in host ip4Domains";
      }
      {
        assertion =
          immichCfg.services.nginx.enable
          && fallbackVhost.forceSSL
          && fallbackVhost.enableACME
          && fallbackVhost.locations."/".proxyPass == "http://[::1]:2283"
          && builtins.elem 80 immichCfg.networking.firewall.allowedTCPPorts
          && builtins.elem 443 immichCfg.networking.firewall.allowedTCPPorts;
        message = "Stage 1 must retain container HTTPS, ACME, and ports 80/443 for IPv6 fallback";
      }
    ];

    failures = map (item: item.message) (builtins.filter (item: !item.assertion) invariants);
    checked = assert lib.assertMsg (failures == []) (lib.concatStringsSep "\n" failures); true;
  in {
    checks.immich-single-ingress = assert checked;
      pkgs.runCommand "check-immich-single-ingress" {} ''
        mkdir -p "$out"
        cat > "$out/result.txt" <<'EOF'
        immich-single-ingress pre-cutover invariants passed (${toString (builtins.length invariants)} checks)
        EOF
      '';
  };
}
