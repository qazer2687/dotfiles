{
  lib,
  pkgs,
  config,
  base16,
  ...
}: let
  # windows-nt maps cleanly onto the Win95 shell palette:
  # base05 #c0c0c0 (ButtonFace), base03 #808080 (Shadow),
  # base07 #ffffff (Highlight), base00 #000000 (text/dark).
  scheme = base16 "windows-nt";

  # W95FA: OFL-licensed scalable recreation of MS Sans Serif, the Win95 UI font.
  w95fa = pkgs.fetchurl {
    url = "https://raw.githubusercontent.com/fontsource/font-files/634de953dba143728c21f51b99255c1ff2753b84/sources/win95fa/files/W95FA.otf";
    hash = "sha256-nhrVNwgweyto4G1DeZsiZ/auxiDdqXK8YnU60WulDys=";
  };

  assets = pkgs.runCommandLocal "win95-waybar-assets" {} ''
    mkdir -p $out
    cp ${./assets/start.png} $out/start.png
    cp ${./assets/checkerboard.png} $out/checkerboard.png
  '';

  # Win95 menu selection color (COLOR_HIGHLIGHT), not in the base16 palette.
  highlight = "000080";
in {
  options.modules.waybar.enable = lib.mkEnableOption "";

  config = lib.mkIf config.modules.waybar.enable {
    home.file.".local/share/fonts/W95FA.otf".source = w95fa;

    # Ensure the asset store paths referenced by the CSS exist at runtime.
    home.file.".local/share/win95-waybar-assets".source = assets;

    programs.waybar = {
      enable = true;
      settings = {
        mainBar = {
          start_hidden = false;
          on-sigusr1 = "show";
          on-sigusr2 = "hide";
          layer = "top";
          position = "bottom";
          height = 60; # 2x the native ~30px taskbar
          margin = "0 0 0 0";
          modules-left = ["custom/start" "custom/sep-start" "hyprland/workspaces"];
          modules-center = [];
          modules-right =
            ["cpu" "memory" "temperature"]
            ++ lib.optionals config.modules.replays.enable ["custom/replays"]
            ++ ["custom/sep-tray" "network" "pulseaudio" "tray" "clock"];

          "custom/start" = {
            format = "Start";
            tooltip = false;
            on-click = "tofi-run | sh";
          };

          # Sunken toolbar dividers, like the ones flanking the native Start button.
          "custom/sep-start" = {
            format = "";
            tooltip = false;
          };

          "custom/sep-tray" = {
            format = "";
            tooltip = false;
          };

          cpu = {
            interval = 2;
            format = "cpu: {usage}%";
            tooltip = false;
          };

          memory = {
            interval = 5;
            format = "mem: {percentage}%";
            tooltip = false;
          };

          temperature = {
            interval = 5;
            hwmon-path = "/sys/class/hwmon/hwmon4/temp1_input";
            format = "temp: {temperatureC}°C";
            tooltip = false;
          };

          pulseaudio = {
            format = "vol: {volume}%";
            tooltip = false;
            format-muted = "vol: muted";
          };

          clock = {
            format = "{:%-I:%M %p}";
            format-alt = "{:%A %d, %H:%M}";
            tooltip = false;
          };

          tray = {
            icon-size = 24;
            spacing = 12;
          };

          network = {
            tooltip = false;
            format = "net: up";
            format-wifi = "net: up";
            format-disconnected = "net: down";
            interval = 30;
          };

          "custom/replays" = lib.mkIf config.modules.replays.enable {
            exec = "${./scripts/replays.sh}";
            return-type = "json";
            interval = 30;
            tooltip = true;
          };

          "hyprland/workspaces" = {
            format = "{icon}";
            format-icons = {
              "1" = "1";
              "2" = "2";
              "3" = "3";
              "4" = "4";
              "5" = "5";
              "6" = "6";
              "7" = "7";
              "8" = "8";
              "9" = "9";
              "10" = "10";
            };
          };
        };
      };

      style = ''
        * {
          border: none;
          border-radius: 0;
          font-family: "W95FA";
          font-size: 22px; /* 2x native 8pt MS Sans Serif */
          min-height: 0;
          color: #${scheme.base00};
        }

        window#waybar {
          background: #${scheme.base05};
          border-top: 2px solid #${scheme.base07};
        }

        /* Raised Win95 button: white highlight top/left, gray shadow bottom/right. */
        #custom-start,
        #workspaces button {
          background-color: #${scheme.base05};
          border-top: 2px solid #${scheme.base07};
          border-left: 2px solid #${scheme.base07};
          border-bottom: 2px solid #${scheme.base03};
          border-right: 2px solid #${scheme.base03};
          color: #${scheme.base00};
        }

        #custom-start {
          font-weight: bold;
          padding: 0 16px 0 46px;
          margin: 6px 4px 6px 6px;
          background-image: url("${assets}/start.png");
          background-repeat: no-repeat;
          background-position: 10px center;
        }

        #workspaces {
          padding: 0;
          margin: 0;
          background-color: transparent;
        }

        #workspaces button {
          padding: 0 16px;
          margin: 6px 2px;
        }

        /* Pressed task button: sunken bevel, dithered face, bold text. */
        #workspaces button.active {
          background-image: url("${assets}/checkerboard.png");
          background-repeat: repeat;
          background-size: 4px 4px;
          border-top: 2px solid #${scheme.base03};
          border-left: 2px solid #${scheme.base03};
          border-bottom: 2px solid #${scheme.base07};
          border-right: 2px solid #${scheme.base07};
          font-weight: bold;
        }

        /* Sunken vertical divider. */
        #custom-sep-start,
        #custom-sep-tray {
          margin: 10px 6px;
          padding: 0;
          background: transparent;
          border-left: 2px solid #${scheme.base03};
          border-right: 2px solid #${scheme.base07};
        }

        /* Notification-area contents: flat text on the taskbar face. */
        #cpu,
        #memory,
        #temperature,
        #custom-replays,
        #network,
        #pulseaudio,
        #clock {
          padding: 0 8px;
          background: transparent;
          color: #${scheme.base00};
        }

        ${lib.optionalString config.modules.replays.enable ''
          #custom-replays.ok {
            color: #${scheme.base0B};
          }

          #custom-replays.error {
            color: #${scheme.base08};
          }
        ''}

        /* Notification area itself: sunken toolbar well. */
        #tray {
          background: #${scheme.base05};
          margin: 6px 4px;
          padding: 0 6px;
          border-top: 2px solid #${scheme.base03};
          border-left: 2px solid #${scheme.base03};
          border-bottom: 2px solid #${scheme.base07};
          border-right: 2px solid #${scheme.base07};
        }

        /* Tray right-click menus are GtkMenu toplevels. Waybar loads this sheet at
           GTK_STYLE_PROVIDER_PRIORITY_USER, so it overrides the GTK theme's rounded menu. */
        #tray menu, menu {
          padding: 4px 0;
          background-color: #${scheme.base05};
          border-top: 2px solid #${scheme.base07};
          border-left: 2px solid #${scheme.base07};
          border-bottom: 2px solid #${scheme.base03};
          border-right: 2px solid #${scheme.base03};
          border-radius: 0px;
          color: #${scheme.base00};
        }

        #tray menu menuitem, menu menuitem {
          padding: 4px 16px;
          border-radius: 0px;
          background-color: transparent;
          color: #${scheme.base00};
        }

        #tray menu menuitem:hover, menu menuitem:hover {
          background-color: #${highlight};
          color: #${scheme.base07};
        }

        #tray menu separator, menu separator {
          background-color: #${scheme.base03};
          min-height: 2px;
          margin: 4px 8px;
        }
      '';
    };
  };
}