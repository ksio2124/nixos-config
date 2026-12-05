# Supervised OpenClaw VM deployments

Themis runs an on-demand systemd service that builds an approved Git commit and
uses deploy-rs to activate it on the OpenClaw VM over the private libvirt bridge.
There is no timer, public listener, or automatic deployment on push. The
runner remains available if the Gateway or a chat disconnects.

## One-time setup

1. Review and merge the deployment configuration, then update the Themis
   checkout and rebuild `.#themis` through existing admin access. This installs
   an idle service template; it does not switch the guest.
2. Provision a dedicated deployment SSH private key on Themis at
   `/etc/openclaw-deploy/guest-ssh-key` (root-owned, mode 0600), or provision it
   through the existing SOPS workflow and change the credential source to
   its decrypted path. Do not commit private key material. Populate
   `/etc/openclaw-deploy/guest-known-hosts` with the independently verified
   guest SSH host key for `192.168.76.2`.
3. Using existing guest admin access, add the public key to the declarative
   authorized keys for `vm`, with `from="192.168.76.1",restrict`, and apply it.
   Verify the actual bridge source address and private SSH reachability. This
   is a guest root-equivalent deployment key because `vm` has passwordless
   sudo. Keep it on Themis; do not give it to OpenClaw. If GitHub requires
   authentication, provision a separate read-only repository credential for
   the runner outside the Nix store.
4. Confirm the guest TLS readiness endpoint and record the previous system
   generation and recovery path. Test switch, readiness timeout, and rollback
   on a disposable guest before production use. Deploy-rs expects a previous
   profile containing `deploy-rs-activate` for reactivation; a generation
   installed by ordinary `nixos-rebuild` may not provide it. Keep independent
   Themis/libvirt access for the first switch; do not assume that automatic
   reactivation of the original generation will work.

## Run a deployment

Review the entire candidate diff, including the lock file: deploying a NixOS
revision trusts its activation code as root. Commit and push the intended
changes, then approve that exact 40-character Git commit by starting the unit
on Themis (replace `COMMIT` in both commands):

    sudo systemctl start --no-block openclawvm-deploy@COMMIT.service
    sudo journalctl -u openclawvm-deploy@COMMIT.service

The unit takes a lock, fetches the exact revision from GitHub, builds the
OpenClaw VM profile, then activates it. The activation checks Gateway readiness
on the guest over HTTPS with certificate verification. Deploy-rs also uses SSH
confirmation and attempts rollback on failure or loss of confirmation. Confirm
the live generation, the Gateway's readiness from outside the guest, and the
requested software versions before closing the deployment.

Chat approval is not wired up. A future integration should ask an independently
authenticated Themis-side approver to authorize this one VM and commit, then
return the durable job status. It should not grant a shell or arbitrary unit
control, or trust an ordinary chat message alone.
