{
  inputs,
  self,
  ...
}: {
  flake.nixosConfigurations.openclawvm = inputs.nixpkgs.lib.nixosSystem {
    modules = [self.nixosModules.hostOpenclawvm];
  };

  flake.nixosModules.hostOpenclawvm = {
    config,
    lib,
    pkgs,
    modulesPath,
    ...
  }: let
    # Seed the shared repository, without reading or copying host secrets.
    # builtins.path prunes excluded directories before descending into them.
    configurationSource = builtins.path {
      path = self.outPath;
      name = "openclawvm-nixos-config";
      filter = path: _type: let
        name = builtins.baseNameOf path;
      in
        name
        != "secrets"
        && name != ".git"
        && name != ".direnv"
        && name != "result"
        && !(lib.hasPrefix ".env" name)
        && !(lib.hasPrefix "result-" name);
    };
  in {
    imports = [
      inputs.preservation.nixosModules.default
      inputs.home-manager.nixosModules.home-manager
      (modulesPath + "/profiles/qemu-guest.nix")
      (modulesPath + "/virtualisation/disk-image.nix")
    ];

    nixpkgs.hostPlatform = "x86_64-linux";
    networking = {
      hostName = "openclawvm";
      useNetworkd = true;
      useDHCP = true;
      firewall.enable = true;
    };
    systemd.network.wait-online.enable = false;
    services.qemuGuest.enable = true;
    zramSwap = {
      enable = true;
      algorithm = "zstd";
      memoryPercent = 50;
    };

    # A real bootable disk: the guest owns its bootloader and system profile.
    # No host-selected kernel, initrd, Nix store, or writable directory shares.
    image = {
      format = "qcow2";
      efiSupport = true;
      baseName = "openclawvm";
    };
    # Bootstrap space for OpenClaw, Codex, and their runtime dependencies.
    virtualisation.diskSize = 16384;
    # Leave room for independently upgraded kernels and rollback generations.
    system.build.image = lib.mkForce (import (modulesPath + "/../lib/make-disk-image.nix") {
      inherit config lib pkgs;
      inherit (config.virtualisation) diskSize;
      inherit (config.image) format baseName;
      partitionTableType = "efi";
      bootSize = "1024M";
    });
    boot = {
      kernelParams = ["console=ttyS0,115200n8"];
      loader = {
        systemd-boot = {
          enable = true;
          configurationLimit = 10;
        };
        # Install the fallback EFI loader too, without needing efivarfs in
        # the image builder. Generation selection uses /boot/loader/loader.conf.
        efi.canTouchEfiVariables = false;
      };
    };
    fileSystems."/boot".options = ["umask=0077"];

    users.users.vm = {
      uid = 1000;
      linger = true;
      isNormalUser = true;
      description = "Self-managed VM administrator";
      extraGroups = ["wheel"];
      openssh.authorizedKeys.keys = [
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILAOh62ZzZpKfFIGzIu4oL9xZ9w47itjGRCFjJ+vlJn2 jack@nixos"
      ];
    };
    security.sudo.extraRules = [
      {
        users = ["vm"];
        commands = [
          {
            command = "ALL";
            options = ["NOPASSWD"];
          }
        ];
      }
    ];
    services.openssh = {
      enable = true;
      settings = {
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
        PermitRootLogin = "no";
      };
    };
    # The serial console is accessible through host libvirt administration.
    services.getty.autologinUser = "vm";

    programs.ssh = {
      knownHosts.themis = {
        hostNames = ["192.168.76.1"];
        publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICetetT2yYqKrvGFRNUrghPKehwQvSFUc52RGEXbtEQo";
      };
      hosts."192.168.76.1" = {
        order = 100;
        StrictHostKeyChecking = true;
        UserKnownHostsFile = "none";
      };
    };
    nix = {
      distributedBuilds = true;
      settings = {
        experimental-features = ["nix-command" "flakes"];
        builders = ["@/etc/nix/machines"];
      };
      buildMachines = [
        {
          hostName = "192.168.76.1";
          sshUser = "root";
          sshKey = "/home/vm/.ssh/id_ed25519";
          systems = ["x86_64-linux"];
          maxJobs = 2;
          speedFactor = 2;
          supportedFeatures = ["nixos-test" "benchmark" "big-parallel"];
        }
      ];
    };
    nixpkgs.config.allowUnfreePredicate = pkg: lib.getName pkg == "antigravity-cli";
    environment.systemPackages = with pkgs; [git gh curl vim jq vulnix antigravity-cli opentofu forgejo-cli];
    environment.variables.EDITOR = "vim";
    time.timeZone = "America/Los_Angeles";
    system.stateVersion = "26.05";

    # Tailscale client: join the headscale tailnet so other tailnet devices
    # can reach this VM's OpenClaw Gateway. Auth key from headscale preauth
    # key; create one via `headscale preauthkeys create` on themis, then
    # write it to /etc/tailscale/authkey.
    services.tailscale = {
      enable = true;
      openFirewall = true;
      useRoutingFeatures = "client";
      authKeyFile = "/etc/tailscale/authkey";
      extraUpFlags = ["--login-server=https://headscale.ksio2124.com"];
    };

    # Allow the OpenClaw Gateway port (18789) over the tailscale interface so
    # other tailnet devices can reach it.
    networking.firewall.interfaces.tailscale0 = {
      allowedTCPPorts = [18789];
      allowedUDPPorts = [41641]; # tailscale
    };

    # Create tailscale config dir so tailscaled can write its state.
    systemd.services.tailscaled = {
      after = ["network-online.target"];
      wants = ["network-online.target"];
    };

    systemd.tmpfiles.rules = [
      "d /etc/tailscale 0755 root root -"
    ];

    # The VM uses the same root flake and host-module layout as themis and
    # xieshi. Seed writable files only once; later guest rebuilds preserve
    # local edits, deletions, and its lock file. No host directory is mounted.
    system.activationScripts.openclawvm-configuration = {
      deps = ["users" "groups"];
      text = ''
        install -d -m 0755 -o vm -g users /etc/nixos
        if [ ! -e /etc/nixos/flake.nix ]; then
          cp -R --no-preserve=mode,ownership ${configurationSource}/. /etc/nixos/
          chown -R vm:users /etc/nixos
          chmod -R u+rwX /etc/nixos
        fi
      '';
    };
  };
}
