{
  lib,
  config,
  pkgs,
  ...
}: {
  options.modules.xdg.enable = lib.mkEnableOption "";

  config = lib.mkIf config.modules.xdg.enable {
    xdg.autostart.enable = true;
    xdg.portal = {
      enable = true;
      extraPortals =
        (with pkgs; [
          xdg-desktop-portal
          xdg-desktop-portal-gnome
          xdg-desktop-portal-gtk
        ])
        # programs.hyprland already adds its configured portalPackage. Adding the
        # nixpkgs one as well duplicates xdg-desktop-portal-hyprland.service when
        # the Hyprland flake input uses a different build.
        ++ lib.optional (!config.programs.hyprland.enable) pkgs.xdg-desktop-portal-hyprland;
      config = {
        common = {
          default = ["gnome"];
          "org.freedesktop.impl.portal.Secret" = ["gnome-keyring"];
        };
        hyprland = {
          default = ["hyprland" "gtk"];
          "org.freedesktop.impl.portal.FileChooser" = ["gtk"];
          "org.freedesktop.impl.portal.OpenURI" = ["gtk"];
        };
      };
    };
  };
}
