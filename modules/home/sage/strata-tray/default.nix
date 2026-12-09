{
  lib,
  config,
  pkgs,
  ...
}: let
  cfg = config.modules.strata-tray;
in {
  options.modules.strata-tray = {
    enable = lib.mkEnableOption "";
    strataPath = lib.mkOption {
      type = lib.types.str;
      default = "/home/alex/.local/bin/strata";
      description = "The strata command the tray shells out to.";
    };
    workingDirectory = lib.mkOption {
      type = lib.types.str;
      default = "/home/alex/Strata";
      description = "Working directory the tray and the commands it spawns run from.";
    };
    statusInterval = lib.mkOption {
      type = lib.types.ints.positive;
      default = 15;
      description = "Seconds between status checks that keep the icon and the menu honest.";
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [pkgs.strata-tray];

    # Only the tray starts at boot: strata itself runs when a menu entry is clicked.
    systemd.user.services.strata-tray = {
      Unit = {
        Description = "Strata tray icon";
        PartOf = ["graphical-session.target"];
        After = ["graphical-session.target"];
      };
      Service = {
        Type = "simple";
        WorkingDirectory = cfg.workingDirectory;
        ExecStart = lib.escapeShellArgs [
          (lib.getExe pkgs.strata-tray)
          "--list"
          "${cfg.strataPath} launch --list-presets"
          # %%s: systemd expands specifiers in ExecStart, so the program gets a literal %s.
          "--start"
          "${cfg.strataPath} launch --preset %%s --no-tui"
          "--stop"
          "${cfg.strataPath} launch --stop"
          "--status"
          "${cfg.strataPath} launch --status"
          "--status-interval"
          (toString cfg.statusInterval)
        ];
        # Stopping or restarting the tray must not take a serving model down with it.
        KillMode = "process";
        Restart = "on-failure";
      };
      Install = {
        WantedBy = ["graphical-session.target"];
      };
    };
  };
}