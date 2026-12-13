{
  lib,
  config,
  base16,
  ...
}: let
  scheme = base16 "black-metal-burzum";
in {
  options.modules.kitty.enable = lib.mkEnableOption "";
  config = lib.mkIf config.modules.kitty.enable {
    programs.kitty = {
      enable = true;

      settings = {
        # Hyprland 0.56+ reports tiled windows as "maximized" to clients; kitty
        # caches that and restores it on the next launch, opening maximized
        # instead of tiled. Don't remember window state (see kitty#10442).
        remember_window_size = false;

        # Font
        font_family = "PragmataPro";
        font_size = 11;
        bold_font = "PragmataPro";

        allow_remote_control = "yes";
        dynamic_background_opacity = "yes";

        # Padding
        window_padding_width = 4;
        window_padding_height = 4;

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

        # Mouse
        mouse_hide_when_typing = false;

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
