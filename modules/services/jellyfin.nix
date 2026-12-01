{
  flake.nixosModules.jellyfin = {
    systemd.services."container@jellyfin".unitConfig.RequiresMountsFor = "/mypool/jellyfin";

    containers.jellyfin = {
      autoStart = true;
      ephemeral = true;
      privateNetwork = true;
      hostBridge = "br0";
      privateUsers = "pick";
      extraFlags = ["--bind=/mypool/jellyfin:/mypool/jellyfin:idmap"];

      config = {
        networking = {
          useNetworkd = true;
          useHostResolvConf = false;
          nftables.enable = true;
          firewall.extraInputRules = ''
            iifname "eth0" ip saddr 192.168.1.0/24 tcp dport 8096 accept
          '';
        };

        systemd.network.networks."10-eth0" = {
          matchConfig.Name = "eth0";
          networkConfig = {
            DHCP = "ipv4";
            IPv6AcceptRA = false;
          };
        };

        services.jellyfin = {
          enable = true;
          dataDir = "/mypool/jellyfin";
        };

        system.stateVersion = "26.05";
      };
    };
  };
}
