{inputs, ...}: {
  flake.nixosModules.hostOpenclawvm = {
    pkgs,
    lib,
    ...
  }: let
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
            };
            agents.defaults = {
              model.primary = "openai/gpt-6.2-sol";
              models = {
                "openrouter/openrouter/free" = {};
                "openrouter/google/gemma-4-31b-it:free" = {};
                "openrouter/liquid/lfm-3-1.7b:free" = {};
                "openrouter/particle-ai/particle-1:free" = {};
                "openrouter/recursive/flint-v1.0:free" = {};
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
                primary = "openrouter/openrouter/free";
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
            EnvironmentFile = "-/home/vm/.config/openclaw/openrouter.env";
            Environment = ["PATH=/run/wrappers/bin:/etc/profiles/per-user/vm/bin:/run/current-system/sw/bin"];
          };
        };
      };
    };
  };
}
