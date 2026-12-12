{
  lib,
  config,
  ...
}: {
  options.modules.opencode = {
    enable = lib.mkEnableOption "";

    serverUrl = lib.mkOption {
      type = lib.types.str;
      default = "http://sage:49374";
      description = "URL of the OpenCode server to connect to, over Tailscale.";
    };
  };

  config = lib.mkIf config.modules.opencode.enable {
    programs.opencode = {
      enable = true;

      # Keep the app-owned cli.json writable by the TUI: declarative CLI
      # settings are written to home-manager-cli.json and layered in via
      # OPENCODE_CLI_CONFIG_CONTENT.
      mutableSettings = true;

      # Attention sounds: ring when a session completes, fails, or opencode
      # needs a question/permission answered. Sound only, no desktop
      # notifications; sounds play through PipeWire even when the terminal
      # is focused.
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
    };

    sops.secrets."opencode/server-password" = {
      sopsFile = ../../../../secrets/opencode.yaml;
    };

    programs.fish.shellInit = ''
      if test -f ${config.sops.secrets."opencode/server-password".path}
        set -gx OPENCODE_PASSWORD (cat ${config.sops.secrets."opencode/server-password".path})
      end
    '';

    programs.fish.functions.opencode = {
      wraps = "opencode";
      body = ''
        command opencode --server ${config.modules.opencode.serverUrl} $argv
      '';
    };
  };
}