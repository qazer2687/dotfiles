{
  lib,
  pkgs,
  ...
}:
{
  imports = [
    ../../modules/home
  ];

  home.packages = with pkgs; [
    obsidian
    mpv
    gdu
    btop
    proton-vpn
    nautilus
    neovim
    cryptsetup
    #gajim
    #helium
    jellyfin-media-player
    calibre
  ];

  modules = {
    # Development
    direnv.enable = true;
    git.enable = true;

    # CLI
    eza.enable = true;
    zoxide.enable = true;
    utilities.enable = true;
    fish.enable = true;
    opencode.enable = true;
    opencode-session-info.enable = true;
    #foot.enable = true;
    kitty.enable = true;
    fastfetch.enable = true;
    #rmpc.enable = true;

    # Theming
    fonts.enable = true;
    theme.enable = true;

    # Desktop Environment
    hyprland.enable = true;
    #niri.enable = true;
    #river.enable = true;
    hyprlock.enable = true;
    #waybar.enable = true;
    quickshell.enable = true;
    mako.enable = true;
    tofi.enable = true;
    hyprsunset.enable = true;

    # Applications
    firefox.enable = true;
    #vscode.enable = true;
    zed.enable = true;
    vesktop.enable = true;

    # Games
    #prismlauncher.enable = true;
    mangohud.enable = true;
  };

  home.stateVersion = "24.11";
  home.homeDirectory = lib.mkForce "/home/alex";

  sops = {
    defaultSopsFormat = "yaml";
    defaultSopsFile = ../../../secrets/default.yaml;
    age.keyFile = "/home/alex/.config/sops/age/keys.txt";
  };
}
