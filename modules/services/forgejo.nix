{
  flake.nixosModules.forgejo = _: {
    # The host forwards the high public port to the container's embedded
    # SSH listener; port 22 remains reserved for host administration.
    networking.nftables.tables = {
      forgejo-ssh-forward = {
        family = "ip";
        content = ''
          chain prerouting {
            type nat hook prerouting priority dstnat; policy accept;
            iifname "wan" fib daddr type local tcp dport 22222 dnat to 192.168.2.2:2222
            iifname { "br0", "br-isolated" } fib daddr type local tcp dport 22222 dnat to 192.168.2.2:2222
            iifname "virbr-openclaw" ip saddr 192.168.76.2 fib daddr type local tcp dport 22222 dnat to 192.168.2.2:2222
          }
        '';
      };
      forgejo-ssh-forward6 = {
        family = "ip6";
        content = ''
          chain prerouting {
            type nat hook prerouting priority dstnat; policy accept;
            iifname "wan" fib daddr type local tcp dport 22222 dnat to [fdcf:4b47:cf30::1a]:2222
            iifname { "br0", "br-isolated" } fib daddr type local tcp dport 22222 dnat to [fdcf:4b47:cf30::1a]:2222
          }
        '';
      };
    };

    containers.forgejo = {
      autoStart = true;
      ephemeral = false;
      privateNetwork = true;
      hostBridge = "br-isolated";
      # Stable address outside Themis's DHCP allocation pool; WAN SSH DNAT
      # must not depend on a changing container lease.
      localAddress = "192.168.2.2/24";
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
              iifname "eth0" tcp dport 2222 accept
            '';
          };
        };

        systemd.network.networks."10-eth0" = {
          matchConfig.Name = "eth0";
          networkConfig.Gateway = "192.168.2.1";
          address = ["192.168.2.2/24" "fdcf:4b47:cf30::1a/64"];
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
              DISABLE_SSH = false;
              SSH_DOMAIN = "forgejo.ksio2124.com";
              SSH_PORT = 22222;
              SSH_LISTEN_HOST = "::";
              SSH_LISTEN_PORT = 2222;
              START_SSH_SERVER = true;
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
