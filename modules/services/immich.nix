{
  flake.nixosModules.immich = {config, ...}: {
    sops.secrets."immich/secretsFile" = {};

    # immich and postgresql both autostart in parallel at boot; immich
    # connects to postgresql.home (database.host below) and can start
    # before Postgres is accepting connections. Same fix as nextcloud.
    systemd.services."container@immich" = {
      after = ["container@postgresql.service"];
      requires = ["container@postgresql.service"];
    };

    containers.immich = {
      autoStart = true;
      #ephemeral = true;
      privateNetwork = true;
      hostBridge = "br-isolated";
      localAddress6 = "fdcf:4b47:cf30::13/64";
      privateUsers = "pick";

      # allowedDevices = [
      #   {
      #     node = "/dev/dri/card0";
      #     modifier = "rw";
      #   }
      #   {
      #     node = "/dev/dri/renderD129";
      #     modifier = "rw";
      #   }
      # ];

      # bi`ndMounts = {
      #   "/dev/dri/card0" = {
      #     hostPath = "/dev/dri/card0";
      #     isReadOnly = false;
      #   };
      #   "/dev/dri/renderD128" = {
      #     hostPath = "/dev/dri/renderD128";
      #     isReadOnly = false;
      #   };
      # };v
      extraFlags = [
        "--load-credential=immich-secretsFile:${config.sops.secrets."immich/secretsFile".path}"
        "--bind=/mypool/immich:/mypool/immich:idmap"
        # "--bind=/dev/dri/card0:/dev/dri/card0"
        # "--bind=/dev/dri/renderD129:/dev/dri/renderD129"
      ];
      config = {
        config,
        pkgs,
        ...
      }: {
        environment.systemPackages = [
          pkgs.libva-utils
          pkgs.ffmpeg
        ];
        users.users.immich.extraGroups = ["video" "render"];
        # hardware.graphics.enable = true;
        hardware.graphics = {
          enable = true;
          extraPackages = [
            pkgs.intel-media-driver
            pkgs.intel-compute-runtime-legacy1
          ];
        };
        networking.useNetworkd = true;

        systemd.network.networks."10-eth0" = {
          matchConfig.Name = "eth0";

          networkConfig = {
            DHCP = "ipv4";
          };
          address = ["fdcf:4b47:cf30::13/64"];
        };
        # hardware.intel-gpu-tools.enable = true;
        networking.nameservers = ["fdcf:4b47:cf30::1"];
        # Stage 3 post-cutover cleanup: container nginx removed. External access
        # now flows through themis host nginx -> container ULA port 2283
        # (immich-api directly). Container nginx is no longer needed.
        services.nginx.enable = false;

        services.immich = {
          enable = true;
          openFirewall = true;
          host = "::";
          database.enable = false;
          database.host = "postgresql.home";
          # accelerationDevices = ["/dev/dri/renderD129"];
          environment = {
            IMMICH_LOG_LEVEL = "verbose";
          };
          machine-learning.environment = {
            # HF_HUB_DISABLE_XET = "1";
            HOME = "/run/immich";
            DEVICE = "OpenVINO";
            IMMICH_LOG_LEVEL = "verbose";
          };
          mediaLocation = "/mypool/immich";
          secretsFile = "/run/credentials/@system/immich-secretsFile";
        };
        security.acme = {
          acceptTerms = true;
          defaults.email = "ksio2124@protonmail.ch";
        };
        # Container DDNS removed: single-ingress DNS is host/OpenTofu-owned
        # (and container DDNS was failing with invalid token 9109).
        # Prevent the host from overwriting resolv.conf with its own potentially invalid one
        networking.useHostResolvConf = false;

        # nginx removed; immich-api listens on 2283 (openFirewall = true)
        system.stateVersion = "26.05"; # Required for running NixOS containers
      };
    };
  };
}
