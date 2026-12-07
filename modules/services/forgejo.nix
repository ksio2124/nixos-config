{
  flake.nixosModules.forgejo = _: {
    containers.forgejo = {
      autoStart = true;
      ephemeral = false;
      privateNetwork = true;
      hostBridge = "br-isolated";
      localAddress6 = "fdcf:4b47:cf30::1a/64";
      privateUsers = "pick";

      config = _: {
        networking = {
          useNetworkd = true;
          useHostResolvConf = false;
          nameservers = ["fdcf:4b47:cf30::1"];
          nftables.enable = true;
          firewall = {
            enable = true;
            # Accept the backend connection from Themis nginx over the bridge.
            extraInputRules = ''
              iifname "eth0" ip6 saddr fdcf:4b47:cf30::1 ip6 daddr fdcf:4b47:cf30::1a tcp dport 3000 accept
            '';
          };
        };

        systemd.network.networks."10-eth0" = {
          matchConfig.Name = "eth0";
          networkConfig.DHCP = "ipv4";
          address = ["fdcf:4b47:cf30::1a/64"];
        };

        services.forgejo = {
          enable = true;
          useWizard = false;
          # The persistent container root holds SQLite, repositories, and
          # the secrets generated at runtime by the NixOS Forgejo module.
          stateDir = "/var/lib/forgejo";
          database.type = "sqlite3";
          settings = {
            server = {
              DOMAIN = "forgejo.ksio2124.com";
              ROOT_URL = "https://forgejo.ksio2124.com/";
              PROTOCOL = "http";
              HTTP_ADDR = "fdcf:4b47:cf30::1a";
              HTTP_PORT = 3000;
              DISABLE_SSH = true;
              START_SSH_SERVER = false;
            };
            service.DISABLE_REGISTRATION = true;
            session.COOKIE_SECURE = true;
          };
        };

        system.stateVersion = "26.05";
      };
    };
  };
}
