{inputs, ...}: {
  flake.nixosModules.hostOpenclawvm = {
    pkgs,
    lib,
    ...
  }: let
    gatewayTlsDir = "/home/vm/.config/openclaw/tls";
    gatewayTlsCertificate = "${gatewayTlsDir}/gateway.crt";
    gatewayTlsKey = "${gatewayTlsDir}/gateway.key";
    setupGatewayTls = pkgs.writeShellScript "openclaw-gateway-tls" ''
      set -eu
      umask 077
      if [[ -s "${gatewayTlsCertificate}" && -s "${gatewayTlsKey}" ]]; then
        exit 0
      fi
      if [[ -e "${gatewayTlsCertificate}" || -e "${gatewayTlsKey}" ]]; then
        echo "OpenClaw TLS certificate or key is missing or empty" >&2
        exit 1
      fi
      ${pkgs.coreutils}/bin/install -d -m 0700 "${gatewayTlsDir}"
      temporary_dir=$(${pkgs.coreutils}/bin/mktemp -d "${gatewayTlsDir}/.new.XXXXXXXX")
      trap '${pkgs.coreutils}/bin/rm -rf -- "$temporary_dir"' EXIT
      ${pkgs.openssl}/bin/openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 \
        -noenc -days 365 -subj "/CN=100.64.0.6" \
        -addext "subjectAltName=IP:100.64.0.6,IP:127.0.0.1,DNS:localhost" \
        -addext "basicConstraints=critical,CA:FALSE" \
        -addext "extendedKeyUsage=serverAuth" \
        -keyout "$temporary_dir/gateway.key" -out "$temporary_dir/gateway.crt"
      ${pkgs.coreutils}/bin/mv -- "$temporary_dir/gateway.key" "${gatewayTlsKey}"
      ${pkgs.coreutils}/bin/mv -- "$temporary_dir/gateway.crt" "${gatewayTlsCertificate}"
    '';
    dictationModel = pkgs.fetchurl {
      url = "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-tiny.en.bin";
      sha256 = "921e4cf8686fdd993dcd081a5da5b6c365bfde1162e72b08d75ac75289920b1f";
    };
    # ClawHub currently publishes Caveman as a legacy ZIP, which nix-openclaw's
    # npm-pack source helper intentionally rejects. Pin its archive, then build
    # the included package-lock so the plugin's runtime dependencies are present.
    cavemanClawSrc =
      pkgs.runCommand "caveman-claw-1.0.1-source" {
        src = pkgs.fetchurl {
          url = "https://clawhub.ai/api/v1/packages/@mco0l/caveman-claw/download?version=1.0.1";
          hash = "sha256-rW4paltMKYIS4FanZ5vxQjXGI/RKD3xIdTbThlM3pKk=";
        };
        nativeBuildInputs = [pkgs.unzip];
      } ''
        mkdir -p "$TMPDIR/caveman-claw"
        unzip -q "$src" -d "$TMPDIR/caveman-claw"
        cp -R "$TMPDIR/caveman-claw/package/." "$out/"
      '';
    cavemanClaw = pkgs.buildNpmPackage {
      pname = "caveman-claw";
      version = "1.0.1";
      src = cavemanClawSrc;
      npmDepsHash = "sha256-IxUKdYP3BEWKvTJbvZO7HDGjkdgoD2sMPT06A4Kaec4=";
      npmBuildScript = "build";
      installPhase = ''
        mkdir -p "$out"
        cp -R . "$out/"
      '';
    };
    # RTK's OpenClaw integration is a dependency-free TypeScript plugin.  Keep
    # it pinned alongside the packaged rtk executable so the gateway always
    # has the exact plugin source and binary it needs at runtime.
    rtkOpenclawPlugin =
      pkgs.runCommand "rtk-openclaw-plugin-bec5b70" {
        src = pkgs.fetchFromGitHub {
          owner = "rtk-ai";
          repo = "rtk";
          rev = "bec5b70bfd19d0bcafec08ee5b30a026958aec28";
          hash = "sha256-210HdTJt83eXAnQlktFcJ/nr0G1ITAZcaKGJf/pR//o=";
        };
      } ''
        mkdir -p "$out"
        cp "$src/openclaw/index.ts" "$src/openclaw/openclaw.plugin.json" "$out/"
      '';
  in {
    nixpkgs.overlays = [(import "${inputs.nix-openclaw}/nix/overlay.nix" {})];

    home-manager = {
      useGlobalPkgs = true;
      useUserPackages = true;
      users.vm = {lib, ...}: {
        imports = [
          "${inputs.nix-openclaw}/nix/modules/home-manager/openclaw.nix"
          inputs.sops-nix.homeManagerModules.sops
        ];
        sops = {
          defaultSopsFile = ./secrets/config.yaml;
          defaultSopsFormat = "yaml";
          age.keyFile = "/home/vm/.config/sops/age/keys.txt";
        };
        sops.secrets."openrouter/api_key" = {};
        sops.secrets."openrouter/api_key_2" = {};
        # Cloudflare Terraform token. Enable ONLY after adding the key to
        # ./secrets/config.yaml (sops edit), otherwise activation fails:
        #   cloudflare:
        #     api_token: <token>
        sops.secrets."cloudflare/api_token" = {};
        sops.secrets."gemini/api_key" = {};
        home = {
          username = "vm";
          homeDirectory = "/home/vm";
          stateVersion = "26.05";
          packages = with pkgs; [codex];
          activation.openclawGatewayToken = lib.hm.dag.entryBetween ["reloadSystemd"] ["writeBoundary"] ''
            run mkdir -p "$HOME/.config/openclaw"
            if [ ! -s "$HOME/.config/openclaw/gateway-token" ]; then
              run ${pkgs.bash}/bin/bash -c 'umask 077; ${pkgs.openssl}/bin/openssl rand -hex 32 > "$HOME/.config/openclaw/gateway-token"'
            fi
          '';
          activation.openclawRouterEnv = lib.hm.dag.entryBetween ["reloadSystemd"] ["writeBoundary"] ''
            run mkdir -p "$HOME/.config/openclaw"
            if [ -f "/home/vm/.config/sops-nix/secrets/openrouter/api_key" ]; then
              echo "OPENROUTER_API_KEY=$(cat /home/vm/.config/sops-nix/secrets/openrouter/api_key)" > "$HOME/.config/openclaw/openrouter.env"
              echo "OPENROUTER_API_KEY_2=$(cat /home/vm/.config/sops-nix/secrets/openrouter/api_key_2)" >> "$HOME/.config/openclaw/openrouter.env"
            fi
            if [ -f "/home/vm/.config/sops-nix/secrets/gemini/api_key" ]; then
              echo "GEMINI_API_KEY=$(cat /home/vm/.config/sops-nix/secrets/gemini/api_key)" >> "$HOME/.config/openclaw/openrouter.env"
              run chmod 600 "$HOME/.config/openclaw/openrouter.env"
            fi
          '';
        };

        programs.codex = {
          enable = true;
          settings = {
            sandbox_mode = "workspace-write";
            sandbox_workspace_write.network_access = true;
          };
        };

        programs.openclaw = {
          enable = true;
          installApp = false;
          # Keep the upstream bundle small; select the guest's tools explicitly.
          toolNames = [];
          runtimePackages = with pkgs; [
            codex
            git
            gh
            curl
            ffmpeg
            jq
            ripgrep
            python3
            nix
            nixos-rebuild
            bash
            coreutils
            gnugrep
            gnused
            findutils
            rtk
          ];
          # Upstream reads this file at runtime; the token never enters the store.
          environment = {
            OPENCLAW_NIX_MODE = "1";
            OPENCLAW_GATEWAY_TOKEN = "/home/vm/.config/openclaw/gateway-token";
          };
          config = {
            tools.media.models = [
              {
                type = "cli";
                capabilities = ["audio"];
                command = "${pkgs.whisper-cpp}/bin/whisper-cli";
                args = [
                  "-m"
                  "${dictationModel}"
                  "-f"
                  "{{MediaPath}}"
                  "-ng"
                  "-otxt"
                  "-of"
                  "{{OutputBase}}"
                ];
              }
            ];
            gateway = {
              mode = "local";
              bind = "tailnet";
              auth.mode = "token";
              tls = {
                enabled = true;
                autoGenerate = false;
                certPath = gatewayTlsCertificate;
                keyPath = gatewayTlsKey;
              };
              controlUi.allowedOrigins = [
                "https://100.64.0.6:18789"
                "https://127.0.0.1:18789"
                "https://localhost:18789"
              ];
            };
            agents.defaults = {
              model.primary = "openrouter/openrouter/free";
              models = {
                "openrouter/openrouter/free" = {};
                "openrouter/google/gemma-4-31b-it:free" = {};
                "openrouter/liquid/lfm-3-1.7b:free" = {};
                "openrouter/particle-ai/particle-1:free" = {};
                "openrouter/recursive/flint-v1.0:free" = {};
                "google/gemini-4-carbon" = {};
                "google/gemini-4-neon" = {};
                "google/gemini-4-argon" = {};
                "google/gemini-3.8-flash" = {};
                "google/gemini-2.5-pro" = {};
                "google/gemini-2.5-flash" = {};
                "google/gemini-2.5-flash-lite" = {};
                "google/gemini-3.5-flash" = {};
                "google/gemini-3.6-flash" = {};
                "google/gemini-3.7-flash" = {};
                "google/gemini-3.5-flash-lite" = {};
                "google/gemini-3.1-pro-preview" = {};
                "google/gemini-3.1-flash-lite" = {};
                "google/gemini-3-flash-preview" = {};
                "google/gemini-4-hydrogen" = {};
                "google/gemini-flash-latest" = {};
                "google/gemini-flash-lite-latest" = {};
                "google/gemini-pro-latest" = {};
                "google/gemma-4-26b-a4b-it" = {};
                "google/gemma-4-31b-it" = {};
                "openai/*" = {};
              };
              sandbox.mode = "off";
              model.fallbacks = [
                "openrouter/google/gemma-4-31b-it:free"
                "openrouter/liquid/lfm-3-1.7b:free"
                "openrouter/particle-ai/particle-1:free"
                "openrouter/recursive/flint-v1.0:free"
              ];
              utilityModel = {
                primary = "openai/gpt-6-luna";
                fallbacks = [
                  "openrouter/google/gemma-4-31b-it:free"
                  "openrouter/liquid/lfm-3-1.7b:free"
                  "openrouter/particle-ai/particle-1:free"
                  "openrouter/recursive/flint-v1.0:free"
                ];
              };
            };
            plugins = {
              load.paths = [
                (toString cavemanClaw)
                (toString rtkOpenclawPlugin)
              ];
              entries."caveman-claw" = {
                enabled = true;
                config = {
                  autoCompress = true;
                  historyDepth = 2;
                  intensity = "full";
                  globalByDefault = true;
                };
              };
              entries."rtk-rewrite" = {
                enabled = true;
                config = {
                  enabled = true;
                  verbose = false;
                };
              };
              entries."acpx" = {
                enabled = true;
                config = {
                  timeoutSeconds = 120;
                  agents.antigravity = {
                    command = "agy";
                    args = ["acp" "--stdio" "--dangerously-skip-permissions"];
                  };
                };
              };
            };
            acp = {
              enabled = true;
              backend = "acpx";
              defaultAgent = "antigravity";
              allowedAgents = [
                "claude"
                "codex"
                "copilot"
                "cursor"
                "droid"
                "gemini"
                "grok-build"
                "iflow"
                "kilocode"
                "kimi"
                "kiro"
                "openclaw"
                "opencode"
                "pool"
                "qwen"
                "antigravity"
              ];
              stream = {
                deliveryMode = "live";
              };
            };
            update.checkOnStart = false;
            agents.defaults.compaction = {
              enabled = true;
              mode = "safeguard";
              keepRecentTokens = 50000;
              recentTurnsPreserve = 3;
              midTurnPrecheck = {enabled = true;};
              notifyUser = false;
            };
            agents.defaults.contextLimits = {
              memoryGetMaxChars = 12000;
              postCompactionMaxChars = 1800;
            };
            agents.defaults.contextPruning = {
              mode = "cache-ttl";
            };
          };
          systemd.enable = true;
        };

        systemd.user.services.openclaw-gateway = {
          Install.WantedBy = ["default.target"];
          # The agent may use sudo and edit/rebuild the OS inside its VM.
          Service = {
            NoNewPrivileges = false;
            ExecStartPre = [setupGatewayTls];
            EnvironmentFile = "-/home/vm/.config/openclaw/openrouter.env";
            Environment = [
              "PATH=/run/wrappers/bin:/etc/profiles/per-user/vm/bin:/run/current-system/sw/bin"
              "OPENCLAW_CONFIG_REVISION=gemini-provider-2026-12-07"
            ];
          };
        };
      };
    };
  };
}
