# Supervised OpenClaw VM deployment (review draft)

These two declarations are intentionally not imported or active. The runner is a
Themis system service, not a child of the OpenClaw Gateway. It accepts one exact
commit from a fixed repository, holds a local deployment lock, and targets only
`nixosConfigurations.openclawvm`. No new listening port is needed.

## Wire in on review

1. Pin deploy-rs in the root flake: `inputs.deploy-rs.url = "github:serokell/deploy-rs/v1.0.0";` and
   `inputs.deploy-rs.inputs.nixpkgs.follows = "nixpkgs";`. Review the scoped lock-file change.
   Add `./proposals/openclawvm-deploy/deploy-profile.nix` to the flake-parts imports.
   Import `../../../proposals/openclawvm-deploy/themis-runner.nix` in the Themis host module.
2. Give Themis a dedicated deploy key using its existing sops-nix module. Declare
   the secret named `openclaw-deploy/guest-ssh-key` in the Themis SOPS configuration;
   keep the private key only on Themis. Put the independently verified guest SSH
   host key for 192.168.76.2 into `/etc/openclaw-deploy/guest-known-hosts` using
   NixOS `environment.etc`. Authorize the public key for guest user `vm` with
   `from="192.168.76.1",restrict`; verify this source address and that port 22
   is privately reachable. This account can switch the guest as root. Do not give
   OpenClaw the deployment key, a general shell on Themis, or permission to start
   arbitrary units. If the GitHub repository needs authentication, configure a
   separate read-only repository credential on Themis without putting it in Nix.
3. Review and commit the Antigravity/TLS edits intended for deployment. Review the
   complete candidate diff, including its lock file, before approving the commit:
   installing a NixOS generation means trusting its activation code as root.
4. Bootstrap the Themis declaration and guest key using existing admin access.
   Confirm the current system profile and record its rollback generation. Standard
   deploy-rs rollback expects the previous profile to provide deploy-rs-activate;
   an ordinary nixos-rebuild generation may not. Keep independent Themis/libvirt
   admin recovery available for the first deployment. Prove the health probe on
   the live guest and test deliberate failure and rollback on a disposable guest
   before relying on this path in production. Prove SSH/check-signature behavior
   with the isolated service credentials on Themis, not the Gateway account.

## Approval and triggering

For the first version, a Themis operator's exact-commit start is the approval:

    sudo systemctl start --no-block openclawvm-deploy@<approved-40-hex-commit>.service
    sudo journalctl -u openclawvm-deploy@<approved-40-hex-commit>.service

No chat-to-Themis approval handler is supplied in this draft. For deployment
from chat, connect an independently authenticated owner approval mechanism on
Themis to this single unit family; bind approval to the exact commit and guest,
and return the durable job status. An ordinary chat message must not itself
start the unit. The Git commit must not contain a way to modify the Themis
approval mechanism: apply changes to the runner via separate Themis admin review.

The activation checks the guest's certificate and Gateway readiness over HTTPS.
SSH confirmation and application readiness are distinct; validate both before
trusting rollback. After a successful run, confirm the live generation,
Gateway readiness from Themis, and the requested CLI version. No timer or public
endpoint is added.
