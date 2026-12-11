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