{
  lib,
  config,
  base16,
  ...
}: let
  scheme = base16 "catppuccin-mocha";
in {
  options.modules.kitty.enable = lib.mkEnableOption "";
  config = lib.mkIf config.modules.kitty.enable {
    programs.kitty = {
      enable = true;

      settings = {
        remember_window_size = false;
        initial_window_width = "1c";
        initial_window_height = "1c";

        # Font
        font_family = "PragmataPro";
        font_size = 18;
        bold_font = "PragmataPro";

        # Padding (a single window_padding_width value sets all four edges;
        # there is no window_padding_height option in kitty).
        window_padding_width = 4;

        # kitty adds thin strips at window edges when the window size is not
        # an exact multiple of the cell size; color them like the adjacent
        # cell instead of the window background, so apps (opencode) whose
        # background differs from kitty's don't show a visible band when
        # their padding is zeroed.
        padding_fill_strategy = "neighboring_cell";

        # Lets `kitty @ set-spacing` work from inside a window (TTY delivery);
        # the opencode fish wrapper drops padding while opencode runs.
        allow_remote_control = "yes";

        # Scrollback
        scrollback_lines = 10000;

        confirm_os_window_close = 0;

        # Tabs disabled - window management is handled by the WM
        tab_bar_style = "hidden";

        # Copy mouse selection to clipboard automatically
        copy_on_select = "clipboard";

        # Cursor
        cursor_shape = "beam";
        cursor_blink_interval = 0.5;

        # Colors – with "#" prefix
        foreground = "#${scheme.base05}";
        background = "#${scheme.base00}";

        cursor = "#${scheme.base06}";
        cursor_text_color = "#${scheme.base00}";

        selection_foreground = "#${scheme.base05}";
        selection_background = "#${scheme.base01}";

        url_color = "#${scheme.base0D}";

        # Standard 16 ANSI colors
        color0 = "#${scheme.base03}";
        color1 = "#${scheme.base08}";
        color2 = "#${scheme.base0B}";
        color3 = "#${scheme.base0A}";
        color4 = "#${scheme.base0D}";
        color5 = "#${scheme.base0E}";
        color6 = "#${scheme.base0C}";
        color7 = "#${scheme.base04}";

        color8 = "#${scheme.base02}";
        color9 = "#${scheme.base08}";
        color10 = "#${scheme.base0B}";
        color11 = "#${scheme.base0A}";
        color12 = "#${scheme.base0D}";
        color13 = "#${scheme.base0E}";
        color14 = "#${scheme.base0C}";
        color15 = "#${scheme.base07}";

        # Extended Colours
        color16 = "#${scheme.base09}";
        color17 = "#${scheme.base06}";
      };

      extraConfig = ''
        map ctrl+c copy_to_clipboard
        map ctrl+v paste_from_clipboard
        map ctrl+shift+c send_text all \x03

        # Disable tab functionality (default bindings)
        map ctrl+shift+t discard_event
        map ctrl+shift+q discard_event
        map ctrl+shift+left discard_event
        map ctrl+shift+right discard_event
        map ctrl+shift+, discard_event
        map ctrl+shift+. discard_event
      '';
    };
  };
}
