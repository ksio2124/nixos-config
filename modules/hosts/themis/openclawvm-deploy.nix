{
  flake.nixosModules.hostThemis = {pkgs, ...}: let
    runDeploy = pkgs.writeShellApplication {
      name = "openclawvm-deploy";
      runtimeInputs = [pkgs.deploy-rs pkgs.nix pkgs.openssh pkgs.util-linux];
      text = ''
        rev="$1"
        if ! [[ "$rev" =~ ^[0-9a-f]{40}$ ]]; then
          echo 'Expected an exact 40-character Git commit' >&2
          exit 2
        fi
        exec 9>"$STATE_DIRECTORY/deploy.lock"
        flock -n 9 || { echo 'Deployment already in progress' >&2; exit 1; }
        export HOME="$STATE_DIRECTORY"
        export NIX_CONFIG='experimental-features = nix-command flakes'
        ssh_opts="-o BatchMode=yes -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile=$CREDENTIALS_DIRECTORY/guest-host-key -i $CREDENTIALS_DIRECTORY/guest-ssh-key"
        # Check the target directly instead of evaluating unrelated hosts.
        deploy --skip-checks --ssh-opts "$ssh_opts" \
          "github:ksio2124/nixos-config/$rev#openclawvm.system" \
          -- --max-jobs 1 --cores 1
      '';
    };
  in {
    users.groups.openclaw-deploy = {};
    users.users.openclaw-deploy = {
      isSystemUser = true;
      group = "openclaw-deploy";
    };
    systemd.services."openclawvm-deploy@" = {
      description = "Deploy approved OpenClaw VM revision %i";
      serviceConfig = {
        Type = "oneshot";
        User = "openclaw-deploy";
        Group = "openclaw-deploy";
        StateDirectory = "openclawvm-deploy";
        StateDirectoryMode = "0700";
        UMask = "0077";
        LoadCredential = [
          "guest-ssh-key:/etc/openclaw-deploy/guest-ssh-key"
          "guest-host-key:/etc/openclaw-deploy/guest-known-hosts"
        ];
        ExecStart = "${runDeploy}/bin/openclawvm-deploy %i";
        TimeoutStartSec = "1h";
        NoNewPrivileges = true;
        PrivateTmp = true;
      };
    };
  };
}
