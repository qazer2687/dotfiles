{
  lib,
  pkgs,
  config,
  ...
}: {
  imports = [
    ../../modules/home
  ];

  # Packages
  home.packages = with pkgs; [
    # Programs
    obsidian
    mpv
    loupe
    proton-vpn
    nautilus
    lutris
    lmstudio
    obs-studio
    boxflat
    vial

    # Utilities
    gdu
    btop
    killall
    dfu-util

    # Wine
    wineWow64Packages.stable
    #wineWowPackages.waylandFull
    winetricks

    go
  ];

  programs.opencode.enable = true;

  # OpenCode V2 takes the Exa web-search key from EXA_API_KEY. The key comes from
  # the encrypted `secrets/opencode.yaml` (sops block at the bottom of this file).
  programs.fish.shellInit = ''
    if test -f ${config.sops.secrets."opencode/exa-api-key".path}
      set -gx EXA_API_KEY (cat ${config.sops.secrets."opencode/exa-api-key".path})
    end
  '';

  modules = {
    # Development
    direnv.enable = true;
    git.enable = true;

    # CLI
    eza.enable = true;
    zoxide.enable = true;
    utilities.enable = true;
    fish.enable = true;
    kitty.enable = true;
    fastfetch.enable = true;

    # Theming
    fonts.enable = true;
    theme.enable = true;

    # Desktop Environment
    hyprland.enable = true;
    #niri.enable = true;
    hyprlock.enable = true;
    hypridle.enable = true;
    waybar.enable = true;
    mako.enable = true;
    tofi.enable = true;
    clipboard.enable = true;

    # Applications
    firefox.enable = true;
    vesktop.enable = true;
    vscode.enable = true;
    zed.enable = true;

    # Gaming
    mangohud.enable = true;
    prismlauncher.enable = true;

    replays.enable = true;
  };

  # Model servers run at full speed when the machine is idle, and give way to
  # other programs when they want the CPU (nice 10, CPUWeight 25 of 100).
  systemd.user.slices.strata = {
    description = "Low-CPU-priority slice for model servers";
    config = {
      CPUWeight = 25;
      IOWeight = 25;
    };
  };

  programs.fish.functions.strata-serve = {
    description = "Start the Strata server in the low-priority slice";
    body = ''systemd-run --user --quiet --slice=strata.slice -p Nice=10 /home/alex/.local/bin/strata launch --preset iq3_xxs-64k --no-tui $argv'';
  };

  home.stateVersion = "25.05";
  home.homeDirectory = lib.mkForce "/home/alex";

  sops = {
    defaultSopsFormat = "yaml";
    defaultSopsFile = ../../../secrets/default.yaml;
    age.keyFile = "/home/alex/.config/sops/age/keys.txt";
    secrets."opencode/exa-api-key" = {
      sopsFile = ../../secrets/opencode.yaml;
    };
  };
}
