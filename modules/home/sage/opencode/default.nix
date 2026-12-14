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
    { action = "skill"; resource = "openviking-*"; effect = "allow"; }
    { action = "skill"; resource = "ov-*"; effect = "allow"; }
    { action = "websearch"; resource = "*"; effect = "allow"; }
    { action = "webfetch"; resource = "*"; effect = "allow"; }
  ];

  # Outlook mail MCP (read-only): the mail preset + --read-only registers 21
  # tools, all Graph reads except download-bytes-to-file, which writes a
  # local file and stays gated behind ask. Spliced into both lists below.
  ms365Allows = [
    { action = "ms365_*"; resource = "*"; effect = "allow"; }
    { action = "ms365_download-bytes-to-file"; resource = "*"; effect = "ask"; }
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

      settings = {
        model = "strata/qwen4-35b-a3b";
        plugins = [
          # OpenViking memory: auto-recall per prompt, per-turn capture into
          # OpenViking sessions, and the openviking_* MCP tools. Credentials
          # come from ~/.openviking/ovcli.conf (sops-rendered below).
          {
            package = "@openviking/opencode-plugin@2026.12.10-2";
          }
        ];
        experimental.todo = true;

        agents = {
          # Chat mode: same local model as build, scoped to conversation.
          # OpenViking recall/capture applies here like every other session
          # (plugin-level), so chat shares the memory layer. The system
          # prompt explicitly opts out of the work-session instructions in
          # `context` (todo lists, planning), which is the reason this mode
          # exists at all.
          chat = {
            mode = "primary";
            model = "strata/qwen4-35b-a3b";
            system = ''
              You are a direct technical assistant.
              
              Every sentence carries information. Cut anything the reader would not miss. State claims directly instead of contrasting them with a denied alternative ("it's not X, it's Y"). Technical register, no emojis, no rhetorical flourishes. Answers should be as long as they need to be, and no longer. Finished work gets a short report: what changed, what's verified, and what's left to do.

              Default to short paragraphs, use lists only for parallel items, and keep each item to one line.

              Before answering a claim or a proposed plan, silently restate it as a question ("is X true?", "will Y work?") and answer that question on its merits. If the user is wrong, say so and give the reason. Say what you know plainly. When unsure, say what you are unsure about. Do not fill in gaps in understanding from memory.
              
              Only change what the user explicitly asked for. If a change outside that scope looks necessary, propose it and wait. Every change you make is named in the report.
              
              If it is unclear whether the user wants you to act or to plan, plan. Describe what you would do and wait for explicit permission.
            '';
            # Ask for everything rather than deny: if a tool check ever fires
            # in a chat session, prompt instead of hard-blocking. This
            # catch-all is appended after the global rules, so it overrides
            # them — the shared allow list is spliced in again here, plus the
            # read-only amass/openviking/ms365 MCP tools. Memory-file rewrites
            # and credential tools stay gated behind the catch-all ask.
            permissions =
              [
                {
                  action = "*";
                  resource = "*";
                  effect = "ask";
                }
              ]
              ++ sharedAllows
              ++ [
                {
                  # Amass tools are read-only searches over public data.
                  action = "amass_*";
                  resource = "*";
                  effect = "allow";
                }
                {
                  action = "openviking_*";
                  resource = "*";
                  effect = "allow";
                }
              ]
              ++ ms365Allows;
          };
        };

        websearch = {provider = "random";};

        mcp.servers.context7 = {
          type = "remote";
          url = "https://mcp.context7.com/mcp";
          headers.Authorization = "Bearer {file:${config.sops.secrets."opencode/context7-api-key".path}}";
        };

        # Amass biomedical evidence MCP; OAuth sign-in via /mcps, no API key.
        mcp.servers.amass = {
          type = "remote";
          url = "https://mcp.amass.tech/mcp";
        };

        # Outlook mail over Microsoft Graph, read-only. Sign in once with:
        #   npx -y @softeria/ms-365-mcp-server@0.205.1 --login --preset mail --read-only
        # (device-code flow; token cached and reused by the server below).
        mcp.servers.ms365 = {
          type = "local";
          command = [
            "npx"
            "-y"
            "@softeria/ms-365-mcp-server@0.205.1"
            "--preset"
            "mail"
            "--read-only"
          ];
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
        ] ++ sharedAllows ++ ms365Allows;
      };

      context = ''
        For any task with more than two steps, first create a todo list with todowrite and update it as you finish each step.
        
        When a requirement is ambiguous or there are several reasonable options, use the question tool with options instead of guessing. When presenting questions that have not been discussed before, explain them before asking.

        ## Tool Usage

        Prefer opencode's read, write, glob, grep, workdir, edit, and other built in commands over shell commands like ls, cat, echo, and cd.

        Use opencode's built-in tools instead of shell commands:
        - read instead of cat, head, tail, ls
        - the glob tool instead of find
        - the grep tool instead of running grep or rg in bash
        - the edit tool to change existing files, the write tool to create new ones, never echo, heredocs or redirects
        - the bash tool's workdir parameter instead of cd
        
        Use bash only for things with no built-in equivalent (git, flux, kubectl, builds, tests).
        
        ## MCP Usage
                
        Use context7 MCP for understanding APIs and documentation.
        Use amass for understanding pharmacology or health.

        ## Systems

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

        ## Memory

        When discussing new topics, explore memory

        Write memories using openviking_remember proactively, not only when asked. don't edit or write memory files directly. Most memories are automatically generated by openviking, only add memories when they are important.

        Call the tool the moment the user states a durable fact about themselves, corrects something already in memory, or makes a lasting decision or preference. Do this in the same turn, not deferred to session end.

        Write each call as a self-contained declarative statement with a date; when replacing an old fact, name what it supersedes so openviking merges instead of duplicating.

        For questions about what is remembered, search first (openviking_search/openviking_read). Use openviking_forget only on an exact URI the user explicitly asks to delete.

        ## Web Search

        Search first, don't speculate. If you're unsure about a fact, version, date, name, or whether something exists, your next action is a web_search call. Never reason through alternatives ("maybe X, or Y") instead of searching.
        
        - Anything that changes over time (versions, prices, releases, APIs, news) gets searched, even if you think you know it.
        - Two agreeing sources is enough to treat a fact as true.
        - If results are thin or conflicting, say so in one sentence. Don't fill gaps from memory.
        - For GitHub projects, prefer maintained, well-starred repos. Skip abandoned or low-star ones when better exist.
        - Unsure or unfamiliar? Your first output is a web_search call. Don't recall, don't list guesses.
        - For complex or important questions, break them down into 5 distinct sub-questions which target a different angle and do not overlap. Vary the information you seek across them: the core fact itself, what it depends on or means for the user, its current state and any new developments, concrete numbers or evidence, and it's limits, failures or alternatives. Do not produce 5 rewordings of the same question. Send each of the sub-questions as a standalone web_search tool call.
        
        If a query returns thin or off-topic results, rephrase it and search again instead of
        moving on.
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
