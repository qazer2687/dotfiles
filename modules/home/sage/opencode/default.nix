{
  lib,
  config,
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
    programs.opencode = {
      enable = true;

      validateFiles.config = true;

      settings = {
        model = "strata/qwen3.8-flash-next-iq3_xxs";
        plugins = ["opencode-mem@latest"];
        experimental.todo = true;

        # Built-in web search rotates the keyed providers below and fails over
        # on rate limits or exhausted quotas. OpenCode 2's background service
        # inherits the environment of the process that starts it, so the keys
        # are exported in fish from the sops plaintext files.
        websearch = {provider = "random";};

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
            variants = [
              { id = "none";   body.reasoning_effort = "none"; }
              { id = "low";    body.reasoning_effort = "low"; }
              { id = "medium"; body.reasoning_effort = "medium"; }
              { id = "xhigh";  body.reasoning_effort = "xhigh"; }
            ];
          };
        };
        
        agents.build.model = "strata/qwen3.8-flash-next-iq3_xxs#medium";
        agents.plan.model = "strata/qwen3.8-flash-next-iq3_xxs#medium";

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
        When a requirement is ambiguous or there are several reasonable options, use the question tool with options instead of guessing.
      '';
    };

    # The plugin's own settings file (the plugin itself is declared in settings.plugins).
    # Kept separate from programs.opencode.settings, which validates against OpenCode's schema.
    xdg.configFile."opencode/opencode-mem.jsonc".source = ./opencode-mem.jsonc;

    sops.secrets = {
      "opencode/exa-api-key" = {sopsFile = ../../../../secrets/opencode.yaml;};
      "opencode/tavily-api-key" = {sopsFile = ../../../../secrets/opencode.yaml;};
      "opencode/tinyfish-api-key" = {sopsFile = ../../../../secrets/opencode.yaml;};
      "opencode/firecrawl-api-key" = {sopsFile = ../../../../secrets/opencode.yaml;};
      "opencode/parallel-api-key" = {sopsFile = ../../../../secrets/opencode.yaml;};
    };

    programs.fish.shellInit = lib.concatStringsSep "\n" (map (p: ''
        if test -f ${config.sops.secrets."opencode/${p.secret}".path}
          set -gx ${p.env} (cat ${config.sops.secrets."opencode/${p.secret}".path})
        end
      '')
      searchProviders);
  };
}
