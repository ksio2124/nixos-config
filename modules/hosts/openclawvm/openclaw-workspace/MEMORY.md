# MEMORY.md - Durable Facts and Decisions

## Project Context

- **Project**: OpenClaw Gateway on self-managed NixOS VM (`openclawvm`)
- **Repo**: `/home/vm/nixos-config`
- **Date started**: 2026-11-30

## OpenClaw Decisions

- **Gateway**: v2026.11.6, mode=local, bind=tailnet, auth=token, sandbox=off, workspace=/home/vm/.openclaw/workspace
- **Main agent is an orchestrator**: routes coding/development work to ACP child sessions via `sessions_spawn` with `runtime:"acp"`; codex→`agentId:"codex"`, antigravity→`agentId:"antigravity"`; workspace AGENTS.md contains "Agent Orchestration (ACP)" section
- **Primary model**: `openrouter/openrouter/free` (OpenRouter free tier, default + configured)
- **Secondary free models**: 
  - `openrouter/google/gemma-4-31b-it:free`
  - `openrouter/liquid/lfm-3-1.7b:free`
  - `openrouter/particle-ai/particle-1:free`
  - `openrouter/recursive/flint-v1.0:free`
- **Auto-model-router skill**: routes ALL tasks to OpenRouter free tier (default `openrouter/free`, complex→gemma-4-31b, multimodal→particle-1, lightweight→lfm-3)
- **Config path**: `/home/vm/.openclaw/openclaw.json` (regular file after Nix rebuild; was symlink to /nix/store)
- **NixOS config**: `/home/vm/nixos-config/modules/hosts/openclawvm/{configuration.nix,home.nix}`; synced to `/etc/nixos/modules/hosts/openclawvm/`
- **Secrets management**: sops-nix + age (flake input `github:Mic92/sops-nix`); age key at `/home/vm/.config/sops/age/keys.txt`; encrypted secrets at `modules/hosts/openclawvm/secrets/config.yaml`; decrypted to `/home/vm/.config/sops-nix/secrets/openrouter/{api_key,api_key_2}`; activation script writes `/home/vm/.config/openclaw/openrouter.env`; Gateway loads via `EnvironmentFiles=/home/vm/.config/openclaw/openrouter.env`
- **Gateway sudo**: user has full sudo; prefer `sudo systemd-run --scope --property=MemoryMax=4G` for memory-heavy commands (vulnix full scan)
- **Compaction enabled**: auto-compaction with safeguard mode, keeps 50k recent tokens, 3 recent turns preserved, mid-turn pressure check active
- **Context limits**: memory_get max 12k chars, post-compaction max 1.8k chars
- **Context pruning**: enabled (cache-ttl mode) — prunes old tool results from in-memory context

## Open TODOs

- [ ] Commit flake.lock + nixos-config changes
- [ ] Review vulnix CVEs and decide on upgrades
- [ ] Set up daily automation for lighter vulnix scan (no-requisites) or defer to host access
- [ ] Delete Ollama model weights (~3.9 GB on disk) — currently kept per user directive

## Notes

- Exec cgroup memory limit ~1984 MiB; full vulnix scan needs >2 GiB → use `sudo systemd-run --scope --property=MemoryMax=4G`
- Ollama models remain on disk at `~/.ollama/models/` (~3.9 GB) but service stopped and removed from Nix config
- Local models disabled per user: "don't run local models"
- Compaction runs on overflow/recovery or usage-based maintenance schedules
- Rate limiting: gateway config will limit API calls per minute; see upcoming runtime-policy settings