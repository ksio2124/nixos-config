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
  in {
    checks.forgejo-single-ingress = assert lib.assertMsg (
      container.autoStart
      && !container.ephemeral
      && container.privateNetwork
      && container.privateUsers == "pick"
      && container.hostBridge == "br-isolated"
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
      && server.DISABLE_SSH
      && !server.START_SSH_SERVER
      && forgejo.settings.service.DISABLE_REGISTRATION
      && forgejo.settings.session.COOKIE_SECURE
    ) "Forgejo must advertise HTTPS clones, disable SSH and registration, and bind HTTP to its backend ULA";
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
      pkgs.runCommand "check-forgejo-single-ingress" {} ''
        touch "$out"
      '';
  };
}
