{inputs, ...}: {
  flake.nixosModules.hostGeodude = {lib, ...}: {
    imports = [inputs.preservation.nixosModules.default];

    boot.tmp.useTmpfs = false;
    boot.tmp.cleanOnBoot = false;

    # Keep the existing directories in place on the SD card. U-Boot reads
    # /boot from that partition directly, before the volatile root is mounted.
    fileSystems = lib.genAttrs ["/boot" "/nix" "/home" "/tmp" "/var/tmp"] (path: {
      device = "/persistent${path}";
      fsType = "none";
      options = ["bind" "x-gvfs-hide"];
      depends = ["/persistent"];
      neededForBoot = true;
    });

    # Reuse the existing account database and jack's password hash without
    # putting credentials in the configuration.
    services.userborn = {
      enable = true;
      passwordFilesLocation = "/persistent/etc";
    };

    preservation = {
      enable = true;
      preserveAt."/persistent" = {
        directories = [
          {
            directory = "/var/lib";
            inInitrd = true;
          }
          "/var/log"
          "/var/cache"
          "/var/spool"
          {
            directory = "/root";
            mode = "0700";
          }
          {
            directory = "/etc/NetworkManager/system-connections";
            mode = "0700";
          }
          "/etc/ssh"
          "/etc/nixos"
        ];
        files = [
          {
            file = "/etc/machine-id";
            inInitrd = true;
          }
        ];
      };
    };

    systemd.suppressedSystemUnits = ["systemd-machine-id-commit.service"];
    systemd.tmpfiles.rules = [
      "d /tmp 1777 root root 10d"
      "d /var/tmp 1777 root root 30d"
    ];
  };
}
