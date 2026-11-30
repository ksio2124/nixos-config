# NixOS maintenance

## Source of truth
- Make persistent changes in this repository, not generated /nix/store files or mutable service overrides. The VM host output is `nixosConfigurations.openclawvm`; host configuration and integrated Home Manager settings live in `modules/hosts/openclawvm/{configuration,home}.nix`. Preserve unrelated local changes.
- Inspect git status/diff, deployed /run/current-system and the actual OpenClaw config symlink before work. Do not assume /etc/nixos is synchronized.
- Preserve sops-nix secret handling; never print decrypted secrets, put them in Nix expressions, or stage them in Git.

## Tooling and quick checks
- Use Alejandra exclusively for Nix formatting. The flake default dev shell contains Alejandra, statix, deadnix and nvd from the locked nixpkgs input.
- After memory preflight, enter `nix develop`. Format only intended files with `alejandra FILE.nix`, then run `bash scripts/check-nix.sh FILE.nix ...`. Avoid unrelated repository-wide formatting.
- Parsing, formatting and linting are quick checks, not proof of successful module evaluation or deployment. New files must be included in the flake source snapshot before flake evaluation; inspect and selectively stage authorized files, never `git add .`.

## Resource and validation gates
- Before Nix evaluation/builds inspect RAM, swap, competing workloads, tool limits and cgroup ancestor limits. Estimate aggregate memory including daemon workers and keep OS/Gateway headroom. The observed execution bound was 1984 MiB; recheck rather than treating it as permanent.
- Do not bypass limits with sudo, systemd-run or detached processes. Lower parallelism does not ensure evaluator memory fits. Pause if safe fit is uncertain.
- One coordinator owns activation; do not run overlapping rebuilds. Delegate only bounded, independent review/documentation tasks to other agents.
- Evaluate only the needed host attribute first, then build without activation. Keep whole-flake checks and dependency upgrades separate and explicitly scoped. Do not update flake.lock incidentally.
- Use pipefail and preserve true exit codes. Record command, measured peak memory, concurrency and outcome in the change report; do not fabricate estimates as measurements.

## Activation and recovery
- Record the previous system generation and rollback command before approved activation. Use sudo for privileged operations. Compare old/new closures with nvd when available.
- For this hosting Gateway, use OpenClaw supervised maintenance and retain its restart path; never restart or replace the Gateway through shell service commands. Nix source remains authoritative.
- After interruption, inspect surviving processes/jobs, journal and current generation before retrying; wrapper termination does not prove work stopped.
- Verify deployed generation, effective model/config settings and service health after reconnect. Report source-edited, checked, built, activated and runtime-tested states separately.
- Do not schedule unattended upgrades, reboots or garbage collection. Do not delete rollback generations as part of ordinary updates.
