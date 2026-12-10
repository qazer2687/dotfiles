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

  # MS Sans Serif 12pt (96 dpi / VGA) from the original Windows 95 SSERIFE.FON,
  # converted by React95/R95-fonts. unitsPerEm=20, so at font-size 20px the
  # glyphs render 1:1 — pixel-perfect, no smoothing.
  r95-sans-serif-12pt = pkgs.fetchurl {
    url = "https://raw.githubusercontent.com/React95/R95-fonts/6a08e4367d092e8f910d6d588b0fe340c367187c/sources/sans-serif/96dpi/12pt/R95-sans-serif-vga-12pt.ttf";
    hash = "sha256-cBsPzS07S3hKms5jSiJ3Ibk9w5FEwO5kyYXxwRLnvyM=";
  };

  # Byte-exact Chicago95 assets (see assets/chicago95/PROVENANCE.md for the
  # pinned repo revision and per-file sha256).
  assets = pkgs.runCommandLocal "win95-waybar-assets" {} ''
    mkdir -p $out
    cp ${./assets/chicago95/start-button.png} $out/start-button.png
    cp ${./assets/chicago95/dither-2x2.png} $out/dither-2x2.png
  '';

  # Win95 system colors not in the base16 palette, copied verbatim from
  # Chicago95 gtk-3.0/gtk.css (@define-color block, "Windows Theme:" comments):
  #   border_light  #dfdfdf  (buttonhilight) — inner top/left of raised controls
  #   border_dark   #000000  (buttondkshadow)
  #   selected_bg   #000080  (hilight) — menu selection
  borderLight = "dfdfdf";
  highlight = "000080";

  # The 1px #a0a0a0 ring around focused window captions is the only window
  # edge spec in Chicago95 (cinnamon/background-assets/bg-2.png; cinnamon.css
  # sets .window-border border: 0px). Used for the Hyprland window border.
  # (Kept here as a comment so the value's origin travels with the config.)

  # Tier C: ~1.5x native taskbar proportions (native bar = 28px, 8pt font).
  barHeight = 42;
in {
  options.modules.waybar.enable = lib.mkEnableOption "";

  config = lib.mkIf config.modules.waybar.enable {
    home.file.".local/share/fonts/R95-sans-serif-vga-12pt.ttf".source = r95-sans-serif-12pt;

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
          height = barHeight;
          margin = "0 0 0 0";
          modules-left = ["custom/start" "custom/sep-start" "hyprland/workspaces"];
          modules-center = [];
          modules-right =
            ["cpu" "memory" "temperature"]
            ++ lib.optionals config.modules.replays.enable ["custom/replays"]
            ++ ["network" "pulseaudio" "tray" "clock"];

          "custom/start" = {
            # The bitmap carries the flag AND the "Start" label (real
            # Chicago95 start-button.png), so the module renders no text.
            # format must stay empty-text-safe: waybar 0.16 hides a custom
            # module whose formatted text is empty UNLESS image-path is set
            # (Custom::update: event_box_.hide() when str, image_path and
            # image_name are all empty), so the sprite is loaded natively
            # via image-path instead of a CSS background-image.
            format = "";
            image-path = "${assets}/start-button.png";
            # Native sprite width (69px). The pixbuf is loaded via
            # create_from_file(path, 69, 69) which fits-within at scale 1.0
            # (source is exactly 69x27 -> no resampling), and the GtkImage
            # snapshot aspect-fits it back to 69x27, centered: 1:1 pixels.
            icon-size = 69;
            tooltip = false;
            on-click = "tofi-run | sh";
          };

          # Sunken toolbar divider, like the one flanking the native Start button.
          "custom/sep-start" = {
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

      # Every value below is copied from Chicago95 (rev 5da19b8) — sources
      # listed inline and in assets/chicago95/PROVENANCE.md. Nothing here is
      # recreated from memory.
      style = ''
        * {
          border: none;
          border-radius: 0;
          font-family: "R95 Sans Serif 12pt";
          font-size: 20px; /* native strike height: 1:1 pixel rendering */
          min-height: 0;
          color: #${scheme.base00};
        }

        /* Taskbar face + edges, copied from gtk-2.0/panel/panel-bg.png:
           face #c0c0c0, top/left edge #ffffff, right/bottom edge #000000,
           inner right/bottom #808080 (box-shadow inset -1px -1px). */
        window#waybar {
          background-color: #${scheme.base05};
          border-top: 1px solid #${scheme.base07};
          border-left: 1px solid #${scheme.base07};
          border-right: 1px solid #000000;
          border-bottom: 1px solid #000000;
          box-shadow: inset -1px -1px #${scheme.base03};
        }

        /* Raised taskbar button — gtk-3.0/gtk-buttons.css `button` rule,
           verbatim (colors inlined): 1px border (#fff top/left, #000
           right/bottom) + inset shadows (#dfdfdf top/left, #808080
           right/bottom) + #c0c0c0 face. Matches panel-button.png. */
        #workspaces button {
          background-color: #${scheme.base05};
          border: 1px solid;
          border-top-color: #${scheme.base07};
          border-right-color: #000000;
          border-left-color: #${scheme.base07};
          border-bottom-color: #000000;
          box-shadow: inset -1px -1px #${scheme.base03}, inset 1px 1px #${borderLight};
          color: #${scheme.base00};
        }

        /* Real Chicago95 Start button bitmap (69x27, flag + label baked in):
           misc/GTK2_start_buttons/windows_32px.png. Loaded natively by the
           module (image-path + icon-size 69 in the config), drawn 1:1 and
           centered — pixel art is never resampled. */
        #custom-start {
          padding: 0;
          margin: 0 4px;
        }

        #workspaces {
          padding: 0;
          margin: 0;
          background-color: transparent;
        }

        /* Uniform Win95 tab buttons: every button the same width (94px content
           + 2x1px bevel = 96px) and 36px tall (34px content + 2x1px bevel),
           vertically centered in the bar. */
        #workspaces button {
          min-width: 94px;
          padding: 0;
          margin: 2px 2px;
          min-height: 34px;
        }

        /* Active task button — gtk-buttons.css `button:active` rule verbatim
           (border swapped: #000 top/left, #fff right/bottom; single inset
           shadow #808080 top/left) + the dithered face from
           gtk-2.0/panel/panel-button-active.png: 1px #c0c0c0/#ffffff
           checkerboard (vendored dither-2x2.png, cropped from the sprite). */
        #workspaces button.active {
          border-top-color: #000000;
          border-right-color: #${scheme.base07};
          border-left-color: #000000;
          border-bottom-color: #${scheme.base07};
          box-shadow: inset 1px 1px #${scheme.base03};
          background-image: url("${assets}/dither-2x2.png");
          background-repeat: repeat;
        }

        /* Etched toolbar divider: sunken 1px pair (#808080 + #ffffff),
           the same edge pair as frame/frame.png outer edges. */
        #custom-sep-start {
          margin: 6px 6px;
          padding: 0;
          background: transparent;
          border-left: 1px solid #${scheme.base03};
          border-right: 1px solid #${scheme.base07};
        }

        /* Notification-area contents: flat text on the taskbar face. */
        #cpu,
        #memory,
        #temperature,
        #custom-replays,
        #network,
        #pulseaudio {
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

        /* Notification area: one sunken box spanning tray + clock. Waybar
           cannot group modules, so the tray supplies the left/top/bottom
           edges and the clock the right/top/bottom; zero margins join them
           seamlessly. Sunken recipe copied from cinnamon/frame/frame.png:
           outer #808080 top/left + #ffffff right/bottom, inner #000000
           top/left (inset 1px 1px) + #dfdfdf right/bottom (inset -1px -1px). */
        #tray {
          background-color: #${scheme.base05};
          margin: 5px 0;
          padding: 0 6px;
          border-top: 1px solid #${scheme.base03};
          border-left: 1px solid #${scheme.base03};
          border-bottom: 1px solid #${scheme.base07};
          border-right: none;
          box-shadow: inset 1px 1px #000000, inset -1px -1px #${borderLight};
        }

        #clock {
          background-color: #${scheme.base05};
          margin: 5px 4px 5px 0;
          padding: 0 8px;
          font-weight: bold; /* matches the Start button label */
          border-top: 1px solid #${scheme.base03};
          border-bottom: 1px solid #${scheme.base07};
          border-right: 1px solid #${scheme.base07};
          border-left: none;
          box-shadow: inset 1px 1px #000000, inset -1px -1px #${borderLight};
          color: #${scheme.base00};
        }

        /* Tray right-click menus are GtkMenu toplevels. Waybar loads this
           sheet at GTK_STYLE_PROVIDER_PRIORITY_USER, so it overrides the
           GTK theme's rounded menu. Raised 1px bevel = gtk-buttons.css
           `button` rule; selection = gtk.css selected_bg_color #000080 /
           selected_fg_color #ffffff. */
        #tray menu, menu {
          padding: 4px 0;
          background-color: #${scheme.base05};
          border: 1px solid;
          border-top-color: #${scheme.base07};
          border-right-color: #000000;
          border-left-color: #${scheme.base07};
          border-bottom-color: #000000;
          box-shadow: inset -1px -1px #${scheme.base03}, inset 1px 1px #${borderLight};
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