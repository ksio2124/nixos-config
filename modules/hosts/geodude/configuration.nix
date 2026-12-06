{
  inputs,
  self,
  ...
}: {
  flake.nixosConfigurations.geodude = inputs.nixpkgs.lib.nixosSystem {
    modules = [self.nixosModules.hostGeodude];
  };

  flake.nixosModules.hostGeodude = {
    lib,
    pkgs,
    ...
  }: {
    imports = [self.nixosModules.nix];

    boot = {
      loader.grub.enable = false;
      loader.generic-extlinux-compatible.enable = true;
      kernelParams = [
        "console=tty1"
        "console=ttyS2,1500000n8"
      ];
      kernel.sysctl = {
        "vm.page-cluster" = 0;
        # The SD card writes about 15 MiB/s. Bound dirty data rather than
        # allowing the default 20% of RAM to accumulate before writeback.
        "vm.dirty_background_bytes" = 16 * 1024 * 1024;
        "vm.dirty_bytes" = 64 * 1024 * 1024;
      };
    };
    # U-Boot is provisioned separately with ubootRock64v2. Its saved environment
    # must retain ramdisk_addr_r=0x10000000 and fdt_addr_r=0x20000000.

    # Experimental 1.392 GHz CPU OPP; retain stock OPPs and thermal protection.
    hardware = {
      enableAllFirmware = true;
      graphics.enable = true;
      deviceTree.overlays = [
        {
          name = "rock64-cpu-oc";
          filter = "rk3328-rock64.dtb";
          dtsText = ''
            /dts-v1/;
            /plugin/;

            / {
              compatible = "pine64,rock64";
              fragment@0 {
                target-path = "/opp-table-0";
                __overlay__ {
                  opp-1392000000 {
                    opp-hz = /bits/ 64 <1392000000>;
                    opp-microvolt = <1350000>;
                    clock-latency-ns = <40000>;
                  };
                };
              };
            };
          '';
        }
      ];
    };

    networking.hostName = "geodude";
    networking.networkmanager.enable = true;
    services.openssh.enable = true;

    # Match the OpenClaw VM's reserved IPv4 address, as on themis.
    users.users.root.openssh.authorizedKeys.keys = [
      ''restrict,from="192.168.76.2" ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFaSniXk60GBUQW50tWaMXFAetl5qwFxdXDSQKy8P+cO vm@openclawvm''
    ];

    security.sudo.extraRules = [
      {
        users = ["jack"];
        commands = [
          {
            command = "ALL";
            options = ["NOPASSWD"];
          }
        ];
      }
    ];

    # Offload builds from geodude to themis over the LAN (geodude is not on
    # Tailscale). themis br0 = 192.168.1.1/24; SSH port 22 is allowed on br0.
    # Authorize geodude's root key on themis and pin themis's verified host key
    # in root's known_hosts on geodude before activating this configuration.
    nix = {
      distributedBuilds = true;
      settings = {
        builders = ["@/etc/nix/machines"];
        # Disable local builds and bound download memory on geodude.
        max-jobs = 0;
        cores = 4;
        download-buffer-size = lib.mkForce (64 * 1024 * 1024);
      };
      buildMachines = [
        {
          hostName = "192.168.1.1";
          sshUser = "root";
          sshKey = "/root/.ssh/id_ed25519";
          systems = ["aarch64-linux" "x86_64-linux"];
          maxJobs = 8;
          speedFactor = 2;
          supportedFeatures = ["nixos-test" "benchmark" "big-parallel"];
          mandatoryFeatures = [];
        }
      ];
    };

    time.timeZone = "America/Los_Angeles";
    i18n.defaultLocale = "en_US.UTF-8";
    # Compressed RAM swap avoids SD-card swap writes on this 4 GiB board.
    zramSwap = {
      enable = true;
      algorithm = "lz4";
      memoryPercent = 50;
    };

    # Mainline RK3328 decoders use V4L2 Request, not FFmpeg's stateful M2M
    # interface. GStreamer's v4l2codecs plugin was tested on both decoders.
    environment.sessionVariables.GST_PLUGIN_SYSTEM_PATH_1_0 = lib.makeSearchPath "lib/gstreamer-1.0" (with pkgs.gst_all_1; [
      gstreamer.out
      gst-plugins-base
      gst-plugins-good
      gst-plugins-bad
    ]);
    security.rtkit.enable = true;
    services.pipewire = {
      enable = true;
      alsa.enable = true;
      pulse.enable = true;
    };
    programs.git.enable = true;
    environment.systemPackages = with pkgs; [
      home-manager
      usbutils
      alsa-utils
      gst_all_1.gstreamer
      gst_all_1.gst-plugins-base
      gst_all_1.gst-plugins-good
      gst_all_1.gst-plugins-bad
      v4l-utils
      ethtool
    ];

    # Preserve the version from the generated Rock64 configuration.
    system.stateVersion = "26.11";
  };
}
