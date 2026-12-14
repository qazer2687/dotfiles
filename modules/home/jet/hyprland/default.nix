{
  lib,
  config,
  pkgs,
  inputs,
  base16,
  ...
}: let
  scheme = base16 "black-metal-burzum";

  raw = lib.generators.mkLuaInline;

  dsp = {
    exec = cmd: raw ''hl.dsp.exec_cmd("${cmd}")'';
    close = raw "hl.dsp.window.close()";
    float = raw ''hl.dsp.window.float({ action = "toggle" })'';
    fullscreen = n: raw "hl.dsp.window.fullscreen(${toString n})";
    layout = msg: raw ''hl.dsp.layout("${msg}")'';
    focusWorkspace = ws: raw ''hl.dsp.focus({ workspace = "${toString ws}" })'';
    moveToWorkspace = ws: raw ''hl.dsp.window.move({ workspace = "${toString ws}" })'';
    drag = raw "hl.dsp.window.drag()";
    resize = raw "hl.dsp.window.resize()";
    raw = cmd: raw ''hl.dsp.exec_raw("${cmd}")'';
  };

  bind' = keys: dsp: {_args = [keys dsp];};
  bindOpts' = keys: dsp: opts: {_args = [keys dsp opts];};
in {
  options.modules.hyprland.enable = lib.mkEnableOption "";

  config = lib.mkIf config.modules.hyprland.enable {
    home.packages = with pkgs; [
      wbg
      brightnessctl
      pamixer
      wlr-randr
    ];

    wayland.windowManager.hyprland = {
      enable = true;
      xwayland.enable = false;
      package = inputs.hyprland.packages.${pkgs.stdenv.hostPlatform.system}.hyprland;
      portalPackage =
        inputs.hyprland.packages.${pkgs.stdenv.hostPlatform.system}.xdg-desktop-portal-hyprland;
      configType = "lua";

      settings = {
        monitor = [
          {
            output = "eDP-1";
            mode = "highrr";
            position = "auto";
            scale = 2;
          }
        ];

        config = {
          xwayland = {
            force_zero_scaling = true;
          };

          general = {
            # Master/Stack
            layout = "master";

            # out = in*2
            gaps_in = 2;
            gaps_out = 4;
            border_size = 1;

            # base05 = text, base0E = mauve
            # base0B = catppuccin-mocha blue
            "col.active_border" = "rgba(${scheme.base0E}ff)";
            "col.inactive_border" = "rgba(${scheme.base02}ff)";

            resize_on_border = true;
            allow_tearing = false;
          };

          master = {
            mfact = 0.60;
            orientation = "left";
          };

          animations = {
            enabled = false;
          };

          input = {
            # Mouse/Pointer
            follow_mouse = 0;
            mouse_refocus = false;

            # Keyboard
            kb_layout = "gb";
            kb_variant = "colemak";
            kb_options = "ctrl:nocaps";

            # Touchpad
            touchpad = {
              tap_to_click = false;
              scroll_factor = 1;
              natural_scroll = true;
              clickfinger_behavior = true;
              middle_button_emulation = true;
              disable_while_typing = true;
            };
          };

          cursor = {
            no_warps = true;
            hide_on_key_press = true;
          };

          render = {
            # Direct scanout attempts to reduce lag when
            # there is only one fullscreen application on a screen.
            direct_scanout = 1;
          };

          debug = {
            # TEMPORARY (debugging jet's Hyprland crash-loop): post-config logs
            # only reach the log file for aquamarine, and stdout is disabled, so
            # Hyprland's own messages (signals, session state) are invisible.
            # This keeps them on stdout -> journal. Remove once diagnosed.
            enable_stdout_logs = true;
          };

          misc = {
            disable_splash_rendering = true;
            disable_hyprland_logo = true;
            #vfr = true;
            vrr = 0;
            # Focus programs that request to be focused, for example
            # pressing a link should switch to the workspace with a browser.
            focus_on_activate = true;
          };
        };

        curve = [
          {
            _args = [
              "snap"
              {
                type = "bezier";
                points = [[0.2 0] [0 1]];
              }
            ];
          }
        ];

        animation = [
          # Disable top level animations which children will inherit.
          {
            leaf = "windows";
            enabled = false;
          }
          {
            leaf = "layers";
            enabled = false;
          }
          {
            leaf = "fade";
            enabled = false;
          }
          {
            leaf = "border";
            enabled = false;
          }
          {
            leaf = "borderangle";
            enabled = false;
          }
          {
            leaf = "zoomFactor";
            enabled = false;
          }
          #{ leaf = "monitorAdded"; enabled = false; }

          {
            leaf = "workspaces";
            enabled = false;
            speed = 2;
            bezier = "snap";
            style = "slide";
          }
        ];

        bind = [
          # Core
          (bind' "SUPER + Return" (dsp.exec "kitty"))
          (bind' "SUPER + E" (dsp.exec "tofi-run | sh"))
          (bind' "SUPER + Q" dsp.close)
          (bind' "SUPER + F" (dsp.fullscreen 0))

          # Workspace Navigation
          (bind' "SUPER + 1" (dsp.focusWorkspace 1))
          (bind' "SUPER + 2" (dsp.focusWorkspace 2))
          (bind' "SUPER + 3" (dsp.focusWorkspace 3))
          (bind' "SUPER + 4" (dsp.focusWorkspace 4))
          (bind' "SUPER + 5" (dsp.focusWorkspace 5))
          (bind' "SUPER + 6" (dsp.focusWorkspace 6))
          (bind' "SUPER + 7" (dsp.focusWorkspace 7))
          (bind' "SUPER + 8" (dsp.focusWorkspace 8))
          (bind' "SUPER + 9" (dsp.focusWorkspace 9))
          (bind' "SUPER + 0" (dsp.focusWorkspace 10))

          # Workspace Manipulation
          (bind' "SUPER + SHIFT + 1" (dsp.moveToWorkspace 1))
          (bind' "SUPER + SHIFT + 2" (dsp.moveToWorkspace 2))
          (bind' "SUPER + SHIFT + 3" (dsp.moveToWorkspace 3))
          (bind' "SUPER + SHIFT + 4" (dsp.moveToWorkspace 4))
          (bind' "SUPER + SHIFT + 5" (dsp.moveToWorkspace 5))
          (bind' "SUPER + SHIFT + 6" (dsp.moveToWorkspace 6))
          (bind' "SUPER + SHIFT + 7" (dsp.moveToWorkspace 7))
          (bind' "SUPER + SHIFT + 8" (dsp.moveToWorkspace 8))
          (bind' "SUPER + SHIFT + 9" (dsp.moveToWorkspace 9))
          (bind' "SUPER + SHIFT + 0" (dsp.moveToWorkspace 10))

          # Window Navigation
          (bind' "SUPER + left" (dsp.raw "cyclenext prev"))
          (bind' "SUPER + right" (dsp.raw "cyclenext"))
          (bind' "SUPER + up" (dsp.raw "cyclenext prev"))
          (bind' "SUPER + down" (dsp.raw "cyclenext"))
          (bind' "SUPER + space" (dsp.layout "swapwithmaster"))
          (bind' "SUPER + h" (dsp.raw "cyclenext prev"))
          (bind' "SUPER + l" (dsp.raw "cyclenext"))

          # Window Manipulation
          (bind' "SUPER + SHIFT + left" (dsp.layout "mfact -0.05"))
          (bind' "SUPER + SHIFT + right" (dsp.layout "mfact +0.05"))

          (bind' "SUPER + SHIFT + F" dsp.float)

          # Move/resize windows with mainMod and dragging
          (bindOpts' "SUPER + mouse:273" dsp.resize {mouse = true;})
          (bindOpts' "SUPER + mouse:272" dsp.drag {mouse = true;})

          # Quit
          (bind' "SUPER + SHIFT + Q" (dsp.raw "exit"))

          # Lock the screen with hyprlock when the lid is closed.
          (bindOpts' "switch:on:Apple SMC power/lid events" (dsp.exec "hyprlock --immediate") {locked = true;})

          # Volume. Will repeat when held.
          (bindOpts' "XF86AudioRaiseVolume" (dsp.exec "${pkgs.pamixer}/bin/pamixer -i 2") {repeating = true;})
          (bindOpts' "XF86AudioLowerVolume" (dsp.exec "${pkgs.pamixer}/bin/pamixer -d 2") {repeating = true;})
          (bindOpts' "XF86AudioMute" (dsp.exec "${pkgs.pamixer}/bin/pamixer -t") {repeating = true;})
          (bindOpts' "XF86AudioMicMute" (dsp.exec "${pkgs.pamixer}/bin/pamixer --default-source -t") {repeating = true;})

          # Brightness
          (bindOpts' "XF86MonBrightnessUp" (dsp.exec "${pkgs.brightnessctl}/bin/brightnessctl set 1%+") {repeating = true;})
          (bindOpts' "XF86MonBrightnessDown" (dsp.exec "${pkgs.brightnessctl}/bin/brightnessctl set 1%-") {repeating = true;})

          # Backlight
          (bindOpts' "SUPER + XF86MonBrightnessUp" (dsp.exec "${pkgs.brightnessctl}/bin/brightnessctl --class leds --device kbd_backlight set 1%+") {repeating = true;})
          (bindOpts' "SUPER + XF86MonBrightnessDown" (dsp.exec "${pkgs.brightnessctl}/bin/brightnessctl --class leds --device kbd_backlight set 1%-") {repeating = true;})

          # Hyprsunset
          (bindOpts' "CTRL + XF86MonBrightnessUp" (dsp.exec "flock -n /tmp/hyprsunset.lock bash -c 'temp=$(hyprctl hyprsunset temperature); [ $temp -le 6000 ] && hyprctl hyprsunset temperature $((temp + 500))'") {repeating = true;})
          (bindOpts' "CTRL + XF86MonBrightnessDown" (dsp.exec "flock -n /tmp/hyprsunset.lock bash -c 'temp=$(hyprctl hyprsunset temperature); hyprctl hyprsunset temperature $((temp - 500))'") {repeating = true;})
        ];
      };

      extraConfig = ''
        -- Add extra config here...

        hl.env("AQ_DRM_DEVICES", "/dev/dri/card1:/dev/dri/card2")

        hl.on("hyprland.start", function()
          hl.exec_cmd("pamixer --set-volume 0 --mute")
          -- Dropped the old "hyprlock -q || loginctl terminate-session" startup guard:
          -- under greetd+uwsm hyprlock fails at startup and the terminate fallback
          -- killed the greeter session every boot (Hyprland runs as a uwsm unit bound
          -- to the session, so greetd crash-looped until start-limit-hit).
          ${lib.optionalString config.modules.quickshell.enable ''hl.exec_cmd("${config.programs.quickshell.package}/bin/qs -c bar")''}
          hl.exec_cmd("${pkgs.wbg}/bin/wbg -s /home/alex/.config/wallpaper/wallpaper.png")
          hl.exec_cmd("hyprctl hyprsunset temperature 3000")
        end)
      '';
    };
  };
}