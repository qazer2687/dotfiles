{
  lib,
  config,
  pkgs,
  ...
}: {
  options.modules.opencode-session-info.enable = lib.mkEnableOption "";

  config = lib.mkIf config.modules.opencode-session-info.enable {
    # Sidebar section with cumulative session token totals (survives
    # compaction) and sent/reply message counts. Source lives in
    # packages/opencode-session-info; registered as a TUI-only CLI plugin so
    # it stays active against remote servers too (jet runs the TUI with
    # --server against sage).
    xdg.configFile."opencode/plugins/opencode-session-info".source = pkgs.opencode-session-info;

    programs.opencode.cli.plugins = [
      {
        package = "${config.xdg.configHome}/opencode/plugins/opencode-session-info";
      }
    ];
  };
}