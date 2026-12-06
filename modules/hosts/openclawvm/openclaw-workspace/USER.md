# USER.md - User Model

Store stable user preferences and profile facts as directives that can guide future sessions.

Use one directive per entry:

```md
<!-- observed: YYYY-MM-DD | status: active -->

- Prefer concise progress updates during implementation work.
```

- Begin each directive with an imperative such as `Always`, `Never`, or `Prefer`.
- Record the observation date and either `active` or `superseded` on the metadata line.
- When a preference changes, mark the old entry `superseded` and rewrite the active directive in place. Never append a contradictory active directive.
- Keep stable communication style, relationships, and active-project context here. Put durable non-profile facts and decisions in `MEMORY.md`.
- Save this file at the workspace root as `USER.md`. It loads every session with a separate 4,000-character budget.

## Directives

<!-- observed: 2026-11-30 | status: active -->

- Always use `sudo` for commands that require root access (system package installs, nixos-rebuild, systemd-run, etc.); the user has full sudo permission and does not need to be asked each time.

<!-- observed: 2026-11-30 | status: active -->

- Prefer concise progress updates during implementation work.

<!-- observed: 2026-11-30 | status: active -->

- Always use the NixOS configuration as the reference for the network and for all declarative changes (nixos-rebuild / config edits), rather than ad-hoc mutations.

<!-- observed: 2026-11-30 | status: active -->

- Always perform a memory preflight before potentially memory-heavy tasks across sessions: inspect current available RAM, swap, competing workloads, and execution-tool/cgroup limits; estimate peak task memory (including child processes and concurrency) and retain headroom for the OS and Gateway. Use the smallest applicable limit, not total installed RAM. Reduce concurrency or split work when needed; if a safe fit cannot be established, pause and explain the uncertainty rather than launch or promise it cannot exceed memory. Never bypass resource limits or assume sudo/systemd-run increases the effective allowance. After a memory-related interruption, inspect surviving processes and completed effects before retrying to avoid overlapping work.

<!-- observed: 2026-11-30 | status: active -->

- Always use Alejandra to format Nix files. Treat the NixOS configuration repository as the source of truth and make persistent system changes declaratively there, not via ad-hoc runtime mutations.

<!-- observed: 2026-11-30 | status: active -->

- Always select the cheapest verified-capable model for delegated tasks across sessions: prefer free hosted models for bounded low-risk work, then verified subscription-authenticated OpenAI models when needed; retain strong review for consequential system changes. Never use local models or paid API fallbacks without explicit approval. Follow the auto-model-router skill and distinguish actual delegation from the current chat model.

## Related

- [Agent workspace](/concepts/agent-workspace)
