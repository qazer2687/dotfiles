{
  lib,
  config,
  pkgs,
  inputs,
  base16,
  ...
}: let
  scheme = base16 "catppuccin-mocha";

  obsSink = "alsa_output.usb-3142_fifine_Microphone-00.analog-stereo";
  obsSource = "alsa_input.usb-3142_fifine_Microphone-00.iec958-stereo";

  obsSessionStart = pkgs.writeShellApplication {
    name = "obs-session-start";
    runtimeInputs = with pkgs; [bash pulseaudio gnugrep procps];
    text = ''
      rm -rf "$HOME/.config/obs-studio/.sentinel"
      if pgrep -f 'obs --minimize-to-tray' >/dev/null; then
        exit 0
      fi

      deadline=$((SECONDS + 30))
      until ${pkgs.pulseaudio}/bin/pactl list short sinks | ${pkgs.gnugrep}/bin/grep -Fq -- '${obsSink}' \
        && ${pkgs.pulseaudio}/bin/pactl list short sources | ${pkgs.gnugrep}/bin/grep -Fq -- '${obsSource}'; do
        (( SECONDS < deadline )) || break
        sleep 0.5
      done

      ${pkgs.pulseaudio}/bin/pactl set-sink-mute '${obsSink}' 0 || true
      ${pkgs.pulseaudio}/bin/pactl set-source-mute '${obsSource}' 0 || true
      ${pkgs.pulseaudio}/bin/pactl set-sink-volume '${obsSink}' 50% || true
      exec ${pkgs.obs-studio}/bin/obs --minimize-to-tray --startreplaybuffer
    '';
  };

  obsSceneDefaults = pkgs.writeShellApplication {
    name = "obs-scene-defaults";
    runtimeInputs = with pkgs; [python3];
    text = ''
      export OBS_SCENE="$HOME/.config/obs-studio/basic/scenes/Untitled.json"
      export OBS_SINK_MONITOR='${obsSink}.monitor'
      export OBS_SOURCE='${obsSource}'
      exec ${pkgs.python3}/bin/python3 ${./scripts/obs-scene-defaults.py}
    '';
  };

  obsPickerOnce = pkgs.writeShellApplication {
    name = "obs-screen-picker-dp3";
    text = ''
      printf '[SELECTION]r/screen:DP-3\n'
    '';
  };

  raw = lib.generators.mkLuaInline;
  luaFn = body: raw ''function() ${body} end'';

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

  # Win95-patched hyprbars: metacity window frame + title-bar structure
  # (gray face, raised bevel, navy caption inset), square beveled caption
  # buttons with exact Chicago95 metacity sprite glyph pixel maps, and gray
  # inactive bar/title colors. Source comes from the pinned hyprland-plugins
  # flake input; the patches live in ./hyprbars-win95/ and must be re-checked
  # whenever the hyprland input is updated.
  hyprbarsSrc = pkgs.runCommandLocal "hyprbars-win95-src" {nativeBuildInputs = [pkgs.patch];} ''
    cp -r ${inputs.hyprland-plugins}/hyprbars $out
    chmod -R u+w $out
    cd $out
    patch -p1 < ${./hyprbars-win95/0001-win95-square-beveled-buttons.patch}
    patch -p1 < ${./hyprbars-win95/0002-win95-inactive-bar-title-colors.patch}
    patch -p1 < ${./hyprbars-win95/0003-win95-exact-sprite-bevel-and-glyphs.patch}
    patch -p1 < ${./hyprbars-win95/0004-win95-metacity-frame-and-caption.patch}
  '';

  hyprbars =
    (inputs.hyprland-plugins.packages.${pkgs.stdenv.hostPlatform.system}.hyprbars).overrideAttrs
    {
      src = hyprbarsSrc;
    };
in {
  options.modules.hyprland.enable = lib.mkEnableOption "";

  config = lib.mkIf config.modules.hyprland.enable {
    home.packages = with pkgs; [
      wbg
      brightnessctl
      pamixer
      wlr-randr
      mpvpaper
      obs-cmd
      wtype
      wl-clipboard
      obsSessionStart
      obsSceneDefaults
      obsPickerOnce
    ];

    xdg.configFile."hypr/xdph.conf".text = ''
      screencopy:custom_picker_binary = ${obsPickerOnce}/bin/obs-screen-picker-dp3
    '';

    home.activation.obsSceneDefaults = lib.hm.dag.entryAfter ["writeBoundary"] ''
      ${obsSceneDefaults}/bin/obs-scene-defaults
    '';

    wayland.windowManager.hyprland = {
      enable = true;
      xwayland.enable = true;
      package = inputs.hyprland.packages.${pkgs.stdenv.hostPlatform.system}.hyprland;
      portalPackage = inputs.hyprland.packages.${pkgs.stdenv.hostPlatform.system}.xdg-desktop-portal-hyprland;
      configType = "lua";
      # Win95-style title bars on every window (the HM module emits the
      # hl.plugin.load() call; the bars themselves are configured in
      # extraConfig below).
      plugins = [hyprbars];

      settings = {
        monitor = [
          {
            output = "DP-3";
            mode = "highres";
            position = "auto";
            scale = 1;
          }
        ];

        config = {
          xwayland = {
            force_zero_scaling = true;
          };

          general = {
            # Master/Stack
            layout = "master";

            gaps_in = 1;
            gaps_out = 2;

            # Win95 window frame: reserved but transparent. The metacity
            # 3D frame (Chicago95 metacity-theme-1.xml: 4px left/right/bottom,
            # #c0c0c0 face, white line at x=1, #808080/black right+bottom
            # edges) cannot be expressed with hyprland's flat border colors,
            # so the patched hyprbars plugin paints it from these reserved 4px
            # (patch 0004). Both focus states transparent: the plugin draws
            # the same frame regardless of focus.
            border_size = 4;
            "col.active_border" = "rgba(00000000)";
            "col.inactive_border" = "rgba(00000000)";

            resize_on_border = true;
            allow_tearing = true;
          };

          master = {
            mfact = 0.65;
            orientation = "left";
          };

          input = {
            # Mouse/Pointer
            follow_mouse = 0;
            mouse_refocus = false;

            # Keyboard
            kb_layout = "gb";
            kb_variant = "colemak";
            kb_options = "ctrl:nocaps";
            kb_model = "pc105";
          };

          cursor = {
            no_warps = true;
            no_hardware_cursors = true;
            inactive_timeout = 5;
            hide_on_key_press = true;
          };

          render = {
            # Direct scanout attempts to reduce lag when
            # there is only one fullscreen application on a screen.
            direct_scanout = 0;
            new_render_scheduling = true;
            cm_auto_hdr = 0;
          };

          misc = {
            disable_splash_rendering = true;
            disable_hyprland_logo = true;
            vrr = 0;
            # Stop "application not responding" popup on minecraft.
            enable_anr_dialog = false;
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
            enabled = true;
            speed = 2;
            bezier = "snap";
            style = "slide";
          }
        ];

        # Required for enabling tearing.
        window_rule = [
          {
            match = {class = ".*";};
            immediate = true;
          }
          # Gamescope windows cannot handle immediate mode, but you can use the --immediate flag in gamescope command.
          #{ match = { class = "^(gamescope)$"; }; immediate = false; }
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
          (bind' "SUPER + space" dsp.float)

          # Window Manipulation
          (bind' "SUPER + SHIFT + left" (dsp.layout "mfact -0.05"))
          (bind' "SUPER + SHIFT + right" (dsp.layout "mfact +0.05"))

          (bind' "SUPER + SHIFT + F" dsp.float)

          # Quit
          (bind' "SUPER + SHIFT + Q" (dsp.raw "exit"))

          # OBS Replay
          (bind' "SUPER + BACKSPACE" (dsp.exec "obs-cmd --websocket obsws://localhost:4455 replay save"))

          # (bind' "SUPER_L" (dsp.exec "pkill -SIGUSR1 waybar"))

          # Whisper
          (bind' "code:191" (dsp.exec "pkill --signal SIGUSR1 -f dictate.py"))

          (bindOpts' "code:191" (dsp.exec "pkill --signal SIGUSR2 -f dictate.py") {released = true;})

          # (bindOpts' "SUPER + SUPER_L" (dsp.exec "pkill -SIGUSR2 waybar") {
          #   released = true;
          #   transparent = true;
          # })

          (bindOpts' "SUPER + mouse:273" dsp.resize {mouse = true;})
          (bindOpts' "SUPER + mouse:272" dsp.drag {mouse = true;})
        ];
      };

      extraConfig = ''
        -- Add extra config here...

        -- Win95 title bars (patched hyprbars plugin). Metacity structure
        -- (Chicago95 metacity-theme-1.xml): gray #c0c0c0 title-bar face with
        -- a raised bevel and an inset caption rectangle -- navy #000080
        -- focused / #808080 unfocused (gtk.css window_title_bg_color /
        -- inactive_title_bg_color) -- over a 4px 3D window frame painted by
        -- the plugin from the transparent border ring. White/silver MS Sans
        -- Serif title, left-aligned (cinnamon.css .window-caption padding 8px),
        -- regular weight (R95 has no bold face; synthetic bold smears the
        -- bitmap font -- metacity and xfwm4 both use regular). Square beveled
        -- gray buttons on the right, glyphs from the metacity button sprites.
        hl.config({
          plugin = {
            hyprbars = {
              bar_height = 28,
              bar_color = "rgb(000080)",
              inactive_bar_color = "rgb(808080)",
              ["col.text"] = "rgb(ffffff)",
              inactive_text_color = "rgb(c0c0c0)",
              bar_text_font = "R95 Sans Serif 12pt",
              bar_text_size = 20, -- px; matches the taskbar bitmap font strike
              bar_text_weight = "normal",
              bar_text_align = "left", -- Win95 titles are left-aligned
              bar_padding = 8, -- cinnamon .window-caption padding-left: 8px
              bar_button_padding = 0, -- Win95 caption buttons form a tight group
              -- inactive_button_color unset on purpose: gtk-windowbuttons.css
              -- uses the same button sprite for :backdrop, so button faces
              -- stay #c0c0c0 when the window is unfocused.
            },
          },
        })

        -- Buttons render right-to-left: close, maximize, minimize.
        -- 16x16: metacity button_width/height are 17/16 (sprite PNGs are
        -- 17x16 with a transparent top/left column/row, visible 16x14); the
        -- plugin draws the bevel rows procedurally and maps the sprites'
        -- visible content 1:1, pixel-perfect at scale 1 (patch 0004). Glyphs
        -- come from the metacity sprite pixel maps; Hyprland has no minimize
        -- dispatch, so that button is decorative.
        hl.plugin.hyprbars.add_button({
          bg_color = "rgb(c0c0c0)",
          fg_color = "rgb(000000)",
          size = 16,
          height = 16,
          icon = "X",
          action = [[hyprctl dispatch 'hl.dsp.window.close()']],
        })
        hl.plugin.hyprbars.add_button({
          bg_color = "rgb(c0c0c0)",
          fg_color = "rgb(000000)",
          size = 16,
          height = 16,
          icon = "□",
          action = [[hyprctl dispatch 'hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" })']],
        })
        hl.plugin.hyprbars.add_button({
          bg_color = "rgb(c0c0c0)",
          fg_color = "rgb(000000)",
          size = 16,
          height = 16,
          icon = "_",
          action = "true",
        })

        hl.on("hyprland.start", function()
          hl.exec_cmd("hyprlock -q || loginctl terminate-session $XDG_SESSION_ID")
          hl.exec_cmd("pamixer --set-volume 50")
          hl.exec_cmd("waybar")
          -- Polkit agent: needed for pkexec (Epic/EAC installers on immutable systems).
          hl.exec_cmd("${pkgs.hyprpolkitagent}/libexec/hyprpolkitagent")
          hl.exec_cmd("${pkgs.wbg}/bin/wbg -s /home/alex/.config/wallpaper/wallpaper.png")
          --hl.exec_cmd('mpvpaper -o "--loop-file=inf" DP-3 /home/alex/.config/wallpaper/wallpaper.mkv')
          hl.exec_cmd("${pkgs.sunsetr}/bin/sunsetr")
          --hl.exec_cmd("vesktop --start-minimized")
          hl.exec_cmd("${obsSessionStart}/bin/obs-session-start")
          --hl.exec_cmd("cd /home/alex/Projects/whisper && /home/alex/Projects/whisper/.venv/bin/python3 dictate.py")
        end)
      '';
    };
  };
}
