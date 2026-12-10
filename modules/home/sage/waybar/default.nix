{
  lib,
  config,
  base16,
  ...
}: let
  scheme = base16 "windows-95";
in {
  options.modules.waybar.enable = lib.mkEnableOption "";

  config = lib.mkIf config.modules.waybar.enable {
    programs.waybar = {
      enable = true;
      settings = {
        mainBar = {
          start_hidden = false;
          on-sigusr1 = "show";
          on-sigusr2 = "hide";
          layer = "top";
          position = "bottom";
          height = 48;
          margin = "0 0 0 0";
          modules-left = 
            ["clock"]
            ++ lib.optionals config.modules.replays.enable ["custom/replays"];
          modules-center = ["hyprland/workspaces"];
          modules-right = ["cpu" "memory" "temperature" "tray" "network" "pulseaudio"];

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
            format = "{:%H:%M}";
            format-alt = "{:%A %d, %H:%M}";
            tooltip = false;
          };

          tray = {
            icon-size = 28;
            spacing = 24;
            reverse-direction = true;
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
          font-family: "DepartureMono";
          font-size: 22px;
          min-height: 0;
        }

        window#waybar {
          background: #${scheme.base01};
        }

        /* Windows 95 raised bevel: light on top/left, dark on bottom/right. */
        #mpris, #clock, #language, #bluetooth, #custom-pingServer, #custom-replays, #tray, #network, #pulseaudio, #cpu, #memory, #temperature {
          padding: 0 16px;
          margin: 4px;
          border-radius: 0px;
          border-top: 2px solid #${scheme.base04};
          border-left: 2px solid #${scheme.base04};
          border-bottom: 2px solid #${scheme.base00};
          border-right: 2px solid #${scheme.base00};
          background: #${scheme.base02};
          color: #${scheme.base05};
        }

        ${lib.optionalString config.modules.replays.enable ''
          #custom-replays.ok {
            color: #${scheme.base0B};
          }

          #custom-replays.error {
            color: #${scheme.base08};
          }
        ''}

        #workspaces {
          padding: 0 2px;
          margin: 4px;
          border-radius: 0px;
          background-color: transparent;
        }

        #workspaces button {
          padding: 0 16px;
          margin: 4px 2px;
          border-radius: 0px;
          background-color: #${scheme.base02};
          border-top: 2px solid #${scheme.base04};
          border-left: 2px solid #${scheme.base04};
          border-bottom: 2px solid #${scheme.base00};
          border-right: 2px solid #${scheme.base00};
          color: #${scheme.base05};
        }

        /* Pressed-in Win95 button: bevel inverted. */
        #workspaces button.active {
          padding: 0 16px;
          margin: 4px 2px;
          border-radius: 0px;
          border-top: 2px solid #${scheme.base00};
          border-left: 2px solid #${scheme.base00};
          border-bottom: 2px solid #${scheme.base04};
          border-right: 2px solid #${scheme.base04};
          background-color: #${scheme.base02};
          color: #${scheme.base06};
        }

        /* Tray right-click menus are GtkMenu toplevels. Waybar loads this sheet at
           GTK_STYLE_PROVIDER_PRIORITY_USER, so it overrides the GTK theme's rounded menu. */
        #tray menu, menu {
          padding: 4px 0;
          background-color: #${scheme.base02};
          border: 1px solid #${scheme.base03};
          border-radius: 0px;
          color: #${scheme.base05};
        }

        #tray menu menuitem, menu menuitem {
          padding: 4px 12px;
          border-radius: 0px;
          background-color: transparent;
          color: #${scheme.base05};
        }

        #tray menu menuitem:hover, menu menuitem:hover {
          background-color: #${scheme.base03};
          color: #${scheme.base05};
        }

        #tray menu separator, menu separator {
          background-color: #${scheme.base03};
          min-height: 1px;
          margin: 2px 8px;
        }
      '';
    };
  };
}
