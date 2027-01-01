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

  # Allow rules every agent should run without prompting. Agent rules are
  # appended after global rules (last match wins), so a blanket `ask` agent
  # like chat overrides the global copies — the shared set is spliced into
  # both lists below, and a new rule only ever needs one edit here.
  sharedAllows = [
    { action = "read"; resource = "*"; effect = "allow"; }
    { action = "glob"; resource = "*"; effect = "allow"; }
    { action = "grep"; resource = "*"; effect = "allow"; }
    { action = "cat"; resource = "*"; effect = "allow"; }
    { action = "echo"; resource = "*"; effect = "allow"; }
    { action = "todowrite"; resource = "*"; effect = "allow"; }
    # { action = "skill"; resource = "openviking-*"; effect = "allow"; }
    # { action = "skill"; resource = "ov-*"; effect = "allow"; }
    { action = "websearch"; resource = "*"; effect = "allow"; }
    { action = "webfetch"; resource = "*"; effect = "allow"; }
  ];

in {
  options.modules.opencode.enable = lib.mkEnableOption "";

  config = lib.mkIf config.modules.opencode.enable {
    # The OpenViking plugin's MCP proxy spawns bare `node` for its tool
    # server; the opencode service's PATH includes ~/.nix-profile/bin.
    home.packages = [pkgs.nodejs];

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

      # Official Blood language skill, vendored from anomalyco/blood @ v0.0.28.
      skills = {
        blood = ./skills/blood;
      };

      settings = {
        model = "strata/qwen4-35b-a3b";
        experimental.todo = true;
        websearch = {provider = "random";};
        shell = lib.getExe pkgs.bashInteractive;
        mcp.servers.context7 = {
          type = "remote";
          url = "https://mcp.context7.com/mcp";
          headers.Authorization = "Bearer {file:${config.sops.secrets."opencode/context7-api-key".path}}";
        };
        mcp.servers.amass = {
          type = "remote";
          url = "https://mcp.amass.tech/mcp";
         };

        providers.strata = {
          name = "Strata";
          package = "@opencode/ai/providers/openai-compatible";
          settings.baseURL = "http://127.0.0.1:8080/v1";
          models."qwen4-35b-a3b" = {
            modelID = "qwen4-35b-a3b";
            name = "Qwen4-35B-A3B";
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

        # Restrictions on top of the base allow policy, plus the shared allow
        # list (see the `let` binding above).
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
        ] ++ sharedAllows; # ++ ms365Allows, commented out with the ms365 integration
      };

      context = ''
        For any task with more than two steps, create a todo list with todowrite first and update it as you finish each step.
        
        When a requirement is ambiguous or there are several reasonable options, use the question tool instead of guessing. Explain anything not yet discussed before asking about it.
        
        ## Agentic Coding
        
        Write no comments unless the reason for something isn't clear from the code. One line max. Never describe what the code does or what you changed. Never use em-dashes.
        
        ## Plan Mode
        
        In plan mode, reply with only the plan. Asking questions first is fine. Never mention plan mode or suggest switching agents. If asked to implement, present the implementation plan.

        Don't provide commands or advise me how to perform a task unless explicitly asked for, otherwise always assume you will be writing the plan for build mode. Don't tell the user to switch out of plan mode.
        
        ## Tool Usage
        
        Use built-in tools over shell commands:
        - read instead of cat, head, tail, ls
        - glob instead of find
        - grep instead of grep or rg
        - edit for existing files and write for new ones, never echo, heredocs or redirects
        - the shell tool's workdir parameter instead of cd
        
        Use shell only when no built-in tool fits (git, flux, kubectl, builds, tests).

        If a test or task needs something that isn't installed (python, jq, etc.), get it temporarily with `nix-shell -p <package> --run "<command>"`. Don't install it permanently.
        
        ## MCP Usage
        
        Use context7 for APIs and documentation.
        Use amass for pharmacology and health.
        
        ## Systems
        
        All my machines run NixOS, configured with flakes and sops-nix, on Tailscale, reachable with passwordless `ssh <hostname>`.
        
        - sage: desktop, this machine
        - jet: M2 MacBook Air laptop
        - coal: ThinkPad T480 laptop
        - fern: k3s node, what I mean by "homelab" or "server"
        - reed: Proxmox node
        
        sage, jet and coal are configured in ~/Projects/dotfiles. fern and reed are in ~/Projects/infra, which uses the same hosts/modules/homes layout.
        
        K3s manifests live in ~/Projects/manifests, where plaintext secrets are allowed. In dotfiles and infra, secrets must go through sops.
        Flux deploys from the manifests main branch: commit and push to deploy, never kubectl apply.
        Before changing cluster config, read NETWORKING.md, BACKUPS.MD and the per-app READMEs there.

        The remote login shell is fish. Run remote commands through bash with a quoted heredoc:
        
        ssh <hostname> bash -s <<'EOF'
        <commands>
        EOF
        
        ## Web Search
        
        Search first, don't speculate. If unsure about a fact, version, date, name or whether something exists, your next action is web_search. Never list guesses instead.
        
        - Always search anything that changes over time (versions, prices, releases, APIs, news).
        - Two agreeing sources are enough.
        - If results are thin or conflicting, say so in one sentence. Don't fill gaps from memory.
        - Prefer maintained, well-starred GitHub repos.
        - For complex or important questions, run 5 separate searches on non-overlapping angles: the core fact, what it means for me, recent developments, numbers or evidence, and limits or alternatives.
      '';
    };

    sops.secrets = {
      "opencode/exa-api-key" = {sopsFile = ../../../../secrets/opencode.yaml;};
      "opencode/tavily-api-key" = {sopsFile = ../../../../secrets/opencode.yaml;};
      "opencode/tinyfish-api-key" = {sopsFile = ../../../../secrets/opencode.yaml;};
      "opencode/firecrawl-api-key" = {sopsFile = ../../../../secrets/opencode.yaml;};
      "opencode/parallel-api-key" = {sopsFile = ../../../../secrets/opencode.yaml;};
      "opencode/context7-api-key" = {sopsFile = ../../../../secrets/opencode.yaml;};
      # OpenViking client config (server URL + API key), read by the
      # openviking opencode plugin and the ov CLI. Rendered to its real path
      # instead of /run/secrets; sops-install-secrets creates the directory.
      "opencode/openviking-cli-conf" = {
        sopsFile = ../../../../secrets/opencode.yaml;
        path = "${config.home.homeDirectory}/.openviking/ovcli.conf";
      };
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
