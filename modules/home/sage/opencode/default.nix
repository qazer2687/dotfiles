{
  lib,
  config,
  pkgs,
  ...
}: let
  searchProviders = [
    {
      env = "EXA_API_KEY";
      secret = "exa-api-key";
    }
    {
      env = "TAVILY_API_KEY";
      secret = "tavily-api-key";
    }
    {
      env = "TINYFISH_API_KEY";
      secret = "tinyfish-api-key";
    }
    {
      env = "FIRECRAWL_API_KEY";
      secret = "firecrawl-api-key";
    }
    {
      env = "PARALLEL_API_KEY";
      secret = "parallel-api-key";
    }
  ];
in {
  options.modules.opencode.enable = lib.mkEnableOption "";

  config = lib.mkIf config.modules.opencode.enable {
    # home.packages = [pkgs.google-chrome];

    # Hermes bridge plugin: binds OpenCode chat-agent sessions to Hermes
    # sessions (X-Hermes-Session-Id) so they show up in the Hermes webui, and
    # refuses any hermes-provider request from a non-chat agent. Source lives
    # in the dotfiles; linked into the config dir declaratively.
    xdg.configFile."opencode/plugins/hermes-bridge".source = ./hermes-bridge;

    programs.opencode = {
      enable = true;

      # Keep the app-owned cli.json writable by the TUI: declarative CLI
      # settings are written to home-manager-cli.json and layered in via
      # OPENCODE_CLI_CONFIG_CONTENT, and declarative opencode settings move
      # to home-manager.json loaded through OPENCODE_CONFIG.
      mutableSettings = true;

      # Attention sounds: ring when a session completes, fails, or opencode
      # needs a question/permission answered. Sound only, no desktop
      # notifications; sounds play through PipeWire even when kitty is
      # focused.
      cli = {
        attention = {
          sound = true;
          notifications = false;
          volume = 0.4;
        };
        tabs = {
          layout = "vertical";
        };
      };

      validateFiles.config = true;

      settings = {
        model = "strata/qwen4-35b-a3b-ud-q4_k_xl";
        plugins = [
          {
            package = "${config.xdg.configHome}/opencode/plugins/hermes-bridge";
            options = {
              baseUrl = "https://hermes-api.qazer.org";
              apiKeyFile = config.sops.secrets."opencode/hermes-api-key".path;
            };
          }
        ];
        experimental.todo = true;

        # Default reasoning variants per primary agent: plan thinks harder,
        # build stays fast. These are defaults only — an explicit /models
        # pick in a session still wins, and the root model field cannot
        # carry a #variant.
        agents = {
          plan.model = "strata/qwen4-35b-a3b-ud-q4_k_xl#high";
          build.model = "strata/qwen4-35b-a3b-ud-q4_k_xl#low";

          # Chat mode: a thin OpenCode UI in front of the Hermes agent on the
          # homelab (hermes-api.qazer.org, tailnet-only). Hermes runs its full
          # agent loop server-side — SOUL.md, skills, OpenViking memory — so
          # the OpenCode-side system prompt stays empty: anything set here is
          # LAYERED ON TOP of Hermes's core prompt, and blank keeps Hermes's
          # voice authoritative. Tools are off on the OpenCode side because
          # Hermes executes its own toolset during the turn.
          chat = {
            mode = "primary";
            model = "hermes/hermes-agent";
            description = "Personal chat with Hermes (homelab agent, OpenViking memory)";
            system = "";
            # Ask for everything rather than deny: if a tool check ever fires
            # in a chat session, prompt instead of hard-blocking.
            permissions = [
              {
                action = "*";
                resource = "*";
                effect = "ask";
              }
            ];
          };
        };

        websearch = {provider = "random";};

        mcp.servers.context7 = {
          type = "remote";
          url = "https://mcp.context7.com/mcp";
          headers.Authorization = "Bearer {file:${config.sops.secrets."opencode/context7-api-key".path}}";
        };

        # mcp.servers.playwright = {
        #   type = "local";
        #   command = [
        #     "${pkgs.playwright-mcp}/bin/playwright-mcp"
        #     "--extension"
        #   ];
        #   environment = {
        #     PLAYWRIGHT_MCP_BROWSER = "chrome";
        #     # NixOS: Chrome lives in /nix/store rather than a standard
        #     # location, so playwright-mcp cannot find it on its own to open
        #     # the extension's connect page.
        #     PLAYWRIGHT_MCP_EXECUTABLE_PATH = "${pkgs.google-chrome}/bin/google-chrome";
        #     # Must be set: prevents the nixpkgs wrapper from forcing isolated
        #     # mode (which overrides --extension) and points at the real Chrome
        #     # profile where the Playwright Extension is installed.
        #     PLAYWRIGHT_MCP_USER_DATA_DIR = "${config.home.homeDirectory}/.config/google-chrome";
        #     PLAYWRIGHT_MCP_EXTENSION_TOKEN = "{file:${config.sops.secrets."opencode/playwright-extension-token".path}}";
        #   };
        # };

        providers.strata = {
          name = "Strata";
          package = "@opencode/ai/providers/openai-compatible";
          settings.baseURL = "http://127.0.0.1:8080/v1";


          models."qwen3.8-flash-next-iq3_xxs" = {
            modelID = "qwen3.8-flash-next-iq3_xxs";
            name = "Qwen3.8-Flash-Next (IQ3_XXS)";
            limit = {
              context = 131072;
              output = 8192;
            };
            capabilities = {
              tools = true;
              input = ["text" "image"];
              output = ["text"];
            };
          };
          
          models."qwen4-35b-a3b-ud-q4_k_xl" = {
            modelID = "qwen4-35b-a3b-ud-q4_k_xl";
            name = "Qwen4-35B-A3B (UD-Q4_K_XL)";
            limit = {
              context = 262144;
              output = 32768;
            };
            capabilities = {
              tools = true;
              input = ["text"];
              output = ["text"];
            };
          };

          models."Qwen4-35B-A3B-Compact.strata" = {
            modelID = "Qwen4-35B-A3B-Compact.strata";
            name = "Qwen4-35B-A3B (Compact)";
            limit = {
              context = 262144;
              output = 32768;
            };
            capabilities = {
              tools = true;
              input = ["text"];
              output = ["text"];
            };
          };

          models."qwen4-35b-a3b-abliterated" = {
            modelID = "qwen4-35b-a3b-abliterated";
            name = "Qwen4-35B-A3B (Abliterated Mix-33G)";
            limit = {
              context = 262144;
              output = 32768;
            };
            capabilities = {
              tools = true;
              input = ["text"];
              output = ["text"];
            };
          };
        };

        # Hermes agent on the homelab (k3s on fern), tailnet-only via
        # hermes-api.qazer.org (private traefik). The API server is
        # OpenAI-compatible; the model name is the Hermes agent name. Key is
        # sops-substituted at config load so the systemd service sees it too
        # (shell env vars don't reach it).
        providers.hermes = {
          name = "Hermes";
          package = "@opencode/ai/providers/openai-compatible";
          settings = {
            baseURL = "https://hermes-api.qazer.org/v1";
            apiKey = "{file:${config.sops.secrets."opencode/hermes-api-key".path}}";
          };
          models."hermes-agent" = {
            modelID = "hermes-agent";
            name = "Hermes Agent";
            limit = {
              context = 131072;
              output = 32768;
            };
            capabilities = {
              # Hermes executes its own toolset server-side during the turn
              # and returns the final answer; OpenCode must not advertise
              # tools it would then be expected to run.
              tools = false;
              input = ["text"];
              output = ["text"];
            };
          };
        };

        permissions = [
          {
            action = "shell";
            resource = "*";
            effect = "allow";
          }
          {
            action = "shell";
            resource = "rm *";
            effect = "ask";
          }
          {
            action = "external_directory";
            resource = "*";
            effect = "allow";
          }
          {
            action = "question";
            resource = "*";
            effect = "allow";
          }
          {
            action = "websearch";
            resource = "*";
            effect = "allow";
          }
        ];
      };

      context = ''
        For any task with more than two steps, first create a todo list with todowrite and update it as you finish each step.
        
        When a requirement is ambiguous or there are several reasonable options, use the question tool with options instead of guessing. When presenting questions that have not been discussed before, explain them before asking.

        Use context7 for understanding APIs and documentation.

        All my machines are NixOS configured via flakes with sops-nix secrets, on Tailscale, reachable with passwordless `ssh <hostname>`.

        sage is the desktop, this machine.
        jet is the M2 MacBook Air laptop.
        coal is the ThinkPad T480 laptop.
        sage, jet, and coal are configured in ~/Projects/dotfiles.

        fern is the k3s node, and is what I'm referring to when I say my homelab or server.
        reed is the Proxmox node.
        fern and reed are configured in ~/Projects/infra, which has the same hosts/modules/homes layout as dotfiles.

        K3s manifests live in ~/Projects/manifests with plaintext secrets, which is allowed.
        The cluster deploys via Flux from the manifests repo's main branch: commit and push to deploy, never kubectl apply directly.
        Read NETWORKING.md, BACKUPS.MD, and per-app READMEs in ~/Projects/manifests before changing cluster config.

        In ~/Projects/dotfiles and ~/Projects/infra, secrets must go through sops, never plaintext.
      '';
    };

    sops.secrets = {
      "opencode/exa-api-key" = {sopsFile = ../../../../secrets/opencode.yaml;};
      "opencode/tavily-api-key" = {sopsFile = ../../../../secrets/opencode.yaml;};
      "opencode/tinyfish-api-key" = {sopsFile = ../../../../secrets/opencode.yaml;};
      "opencode/firecrawl-api-key" = {sopsFile = ../../../../secrets/opencode.yaml;};
      "opencode/parallel-api-key" = {sopsFile = ../../../../secrets/opencode.yaml;};
      "opencode/context7-api-key" = {sopsFile = ../../../../secrets/opencode.yaml;};
      "opencode/playwright-extension-token" = {sopsFile = ../../../../secrets/opencode.yaml;};
      "opencode/hermes-api-key" = {sopsFile = ../../../../secrets/opencode.yaml;};
    };

    programs.fish.shellInit = lib.concatStringsSep "\n" (map (p: ''
        if test -f ${config.sops.secrets."opencode/${p.secret}".path}
          set -gx ${p.env} (cat ${config.sops.secrets."opencode/${p.secret}".path})
        end
      '')
      searchProviders);

    programs.fish.functions.opencode = {
      wraps = "opencode";
      body = ''
        if set -q KITTY_WINDOW_ID
          kitty @ set-spacing padding=0 >/dev/null 2>&1
        end
        command opencode $argv
        set -l code $status
        if set -q KITTY_WINDOW_ID
          kitty @ set-spacing padding=default >/dev/null 2>&1
        end
        return $code
      '';
    };

    # Keep the background service running from boot (greetd auto-logs-in
    # into the graphical session) so remote clients like jet can always
    # connect over Tailscale.
    systemd.user.services.opencode = {
      Unit.Description = "OpenCode background service";
      Service = {
        Type = "oneshot";
        RemainAfterExit = true;
        # mutableSettings moves the declarative opencode.json to
        # home-manager.json, loaded via OPENCODE_CONFIG — which systemd user
        # services don't inherit from home.sessionVariables. Without this the
        # background server loses model/permissions/MCP config.
        Environment = "OPENCODE_CONFIG=${config.xdg.configHome}/opencode/home-manager.json";
        # The service binds to sage's Tailscale address; wait for the
        # interface to come up before starting. Fail the unit if Tailscale
        # never does.
        TimeoutStartSec = "3min";
        ExecStartPre = pkgs.writeShellScript "opencode-wait-tailscale" ''
          until [ -n "$(${pkgs.iproute2}/bin/ip -4 -o addr show dev tailscale0 2>/dev/null)" ]; do
            sleep 1
          done
        '';
        ExecStart = "${lib.getExe pkgs.opencode} service start";
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };
  };
}
