{
  flake.nixosModules.hostOpenclawvm = {
    # Explicit state locations on the guest's own persistent root disk.
    # There is no volatile-root/reset configuration and no host bind mount.
    preservation = {
      enable = true;
      preserveAt."/persistent".directories = [
        {
          directory = "/home/vm";
          user = "1000";
          group = "100";
          mode = "0700";
          inInitrd = true;
        }
        {
          directory = "/etc/nixos";
          user = "1000";
          group = "100";
          inInitrd = true;
        }
        {
          directory = "/etc/ssh";
          # sshd drops privileges to the account being authenticated while
          # reading authorized_keys, so this directory must be traversable.
          mode = "0755";
          inInitrd = true;
        }
        {
          directory = "/var/lib";
          inInitrd = true;
        }
        "/var/log"
      ];
    };
  };
}
