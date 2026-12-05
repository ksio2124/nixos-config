{
  inputs,
  self,
  ...
}: let
  pkgs = inputs.nixpkgs.legacyPackages.x86_64-linux;
  system = self.nixosConfigurations.openclawvm.config.system.build.toplevel;
  activate = inputs.deploy-rs.lib.x86_64-linux.activate;
  # Check the live Gateway before deploy-rs can confirm the activation.
  switchAndCheck = ''
    cd /tmp
    "$PROFILE/bin/switch-to-configuration" switch
    for _ in {1..60}; do
      if ${pkgs.curl}/bin/curl --silent --fail --max-time 2 \
        --cacert /home/vm/.config/openclaw/tls/gateway.crt \
        https://100.64.0.6:18789/readyz >/dev/null; then
        exit 0
      fi
      ${pkgs.coreutils}/bin/sleep 2
    done
    echo 'Gateway never became ready over TLS' >&2
    exit 1
  '';
in {
  flake.deploy.nodes.openclawvm = {
    hostname = "192.168.76.2";
    sshUser = "vm";
    autoRollback = true;
    magicRollback = true;
    activationTimeout = 480;
    confirmTimeout = 120;
    profiles.system = {
      user = "root";
      path = activate.custom system switchAndCheck;
    };
  };
}
