{self, ...}: {
  perSystem = {pkgs, ...}: let
    inherit (pkgs) lib;
    themis = self.nixosConfigurations.themis.config;
    container = themis.containers.forgejo;
    forgejo = container.config.services.forgejo;
    server = forgejo.settings.server;
    domain = "forgejo.ksio2124.com";
    nginx = themis.services.nginx;
    vhost = nginx.virtualHosts.${domain};
    location = vhost.locations."/";
    cert = themis.security.acme.certs.${domain};
    unbound = themis.services.unbound;
    ddns = themis.services.cloudflare-ddns;
    forward4 = themis.networking.nftables.tables.forgejo-ssh-forward;
    forward6 = themis.networking.nftables.tables.forgejo-ssh-forward6;
  in {
    checks.forgejo-single-ingress = assert lib.assertMsg (
      container.autoStart
      && !container.ephemeral
      && container.privateNetwork
      && container.privateUsers == "pick"
      && container.hostBridge == "br-isolated"
      && container.localAddress == "192.168.2.2/24"
      && container.localAddress6 == "fdcf:4b47:cf30::1a/64"
      && forgejo.enable
      && !forgejo.useWizard
      && forgejo.stateDir == "/var/lib/forgejo"
      && forgejo.database.type == "sqlite3"
    ) "Forgejo must autostart in a persistent isolated container with local SQLite state";
    assert lib.assertMsg (
      server.DOMAIN
      == domain
      && server.ROOT_URL == "https://${domain}/"
      && server.PROTOCOL == "http"
      && server.HTTP_ADDR == "fdcf:4b47:cf30::1a"
      && server.HTTP_PORT == 3000
      && !server.DISABLE_SSH
      && server.START_SSH_SERVER
      && server.SSH_DOMAIN == domain
      && server.SSH_PORT == 22222
      && server.SSH_LISTEN_HOST == "::"
      && server.SSH_LISTEN_PORT == 2222
      && forgejo.settings.service.DISABLE_REGISTRATION
      && forgejo.settings.session.COOKIE_SECURE
    ) "Forgejo must advertise HTTPS and high-port SSH clones, disable registration, and bind HTTP to its backend ULA";
    assert lib.assertMsg (
      nginx.enable
      && vhost.forceSSL
      && vhost.useACMEHost == domain
      && location.proxyPass == "http://[fdcf:4b47:cf30::1a]:3000"
      && location.recommendedProxySettings
      && lib.hasInfix "proxy_bind fdcf:4b47:cf30::1;" location.extraConfig
      && cert.domain == domain
      && cert.dnsProvider == "cloudflare"
      && cert.dnsResolver == "1.1.1.1:53"
      && container.config.networking.firewall.enable
      && lib.hasInfix "tcp dport 2222 accept" container.config.networking.firewall.extraInputRules
      && !(builtins.elem 3000 container.config.networking.firewall.allowedTCPPorts)
      && lib.hasInfix "ip6 saddr fdcf:4b47:cf30::1 ip6 daddr fdcf:4b47:cf30::1a tcp dport 3000 accept" container.config.networking.firewall.extraInputRules
    ) "Themis nginx must terminate HTTPS and reach the source-restricted Forgejo backend";
    assert lib.assertMsg (
      unbound.enable
      && builtins.elem ''"forgejo.ksio2124.com." transparent'' unbound.settings.server.local-zone
      && builtins.elem ''"forgejo.ksio2124.com. IN A 192.168.1.1"'' unbound.settings.server.local-data
      && builtins.elem ''"forgejo.ksio2124.com. IN AAAA fdcf:4b47:cf30::1"'' unbound.settings.server.local-data
      && !(builtins.elem domain (ddns.domains ++ ddns.ip4Domains ++ ddns.ip6Domains))
    ) "Forgejo split DNS must target Themis nginx and leave public DNS outside host DDNS";
    assert lib.assertMsg (
      forward4.family
      == "ip"
      && lib.hasInfix "tcp dport 22222 dnat to 192.168.2.2:2222" forward4.content
      && lib.hasInfix ''iifname "virbr-openclaw" ip saddr 192.168.76.2'' forward4.content
      && forward6.family == "ip6"
      && lib.hasInfix "tcp dport 22222 dnat to [fdcf:4b47:cf30::1a]:2222" forward6.content
      && !(builtins.elem 22222 themis.networking.firewall.interfaces.wan.allowedTCPPorts)
    ) "Themis must DNAT the dedicated WAN SSH port to Forgejo without opening it on the host";
      pkgs.runCommand "check-forgejo-single-ingress" {} ''
        touch "$out"
      '';
  };
}
