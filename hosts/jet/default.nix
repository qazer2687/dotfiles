{pkgs, inputs, ...}: {
  imports = [
    ../../hardware/jet
  ];

  networking.hostName = "jet";

  users.users = {
    alex = {
      isNormalUser = true;
      extraGroups = ["networkmanager" "wheel" "video" "audio" "dialout" "render"];
      shell = pkgs.fish;
      hashedPassword = "$6$qRDf73LqqlnrtGKd$fwNbmyhVjAHfgjPpM.Wn8YoYVbLRq1oFWN15fjP3b.cVW8Dv3s/7q8NY4WBYY7x1Xe71S.AHpuqL1PY6IJe0x1";
    };
  };

  programs.fish.enable = true;

  hardware = {
    asahi = {
      enable = true;
      setupAsahiSound = true;
      # Firmware is read from the ESP at boot (vendorfw/firmware.cpio,
      # regenerated with the Asahi installer after each macOS update).

      avd = {
        vaapi-support = true;
        # M2 has no AV1 decoder; listing it is inert.
        codecs = ["vp9" "av1" "h264"];
      };
    };
  };

  services.udev = {
    extraRules = ''
      # Allow backlight control for non-root users.
      ACTION=="add", SUBSYSTEM=="backlight", KERNEL=="apple-panel-bl", RUN+="${pkgs.coreutils}/bin/chmod 0664 /sys/class/backlight/apple-panel-bl/brightness"
    '';
  };

  hardware.keyboard.qmk.enable = true;

  # Disable power button (short press) and sleep/suspend button.
  services.logind.settings.Login = {
    HandlePowerKey = "ignore";
    HandleSuspendKey = "ignore";
    HandleHibernateKey = "ignore";
  };

  boot = {
    kernelParams = [
      # Enables the pixels horizontal of the notch.
      # Note that apple_dcp has been renamed to appledrm.
      "appledrm.show_notch=1"

      # Quiet boot.
      #"quiet"
      #"splash"
      #"vt.global_cursor_default=0"
      #"systemd.show_status=false"
      #"udev.log_level=3"
    ];
    kernel.sysctl = {
      # Swap aggressively into zram (cheap, in-RAM); no swap readahead.
      "vm.swappiness" = 180;
      "vm.page-cluster" = 0;

      "vm.mmap_rnd_bits" = 24;
    };
  };

  # Nautilus trash support.
  services.gvfs.enable = true;

  # Autologin and hide getty messages.
  services.getty = {
    autologinUser = "alex";
    extraArgs = [
      "--skip-login"
      "--nonewline"
      "--noissue"
      "--noclear"
      "--nohostname"
    ];
  };
  # Launch Hyprland directly, like sage does (greetd -> start-hyprland).
  # The uwsm stack (uwsm start default + wayland-wm@ unit) tore the session
  # down right after Hyprland reached the event loop (session-target BindsTo
  # teardown -> SIGTERM -> clean exit 0), crash-looping greetd until
  # start-limit-hit.
  services.greetd = {
    enable = true;
    settings = {
      default_session = {
        command = "start-hyprland";
        user = "alex";
      };
    };
  };

  programs.hyprland = {
    enable = true;
    withUWSM = false;
    # Keep the session compositor in sync with the Hyprland build used by
    # home-manager (and any native plugins).
    package = inputs.hyprland.packages.${pkgs.stdenv.hostPlatform.system}.hyprland;
    portalPackage = inputs.hyprland.packages.${pkgs.stdenv.hostPlatform.system}.xdg-desktop-portal-hyprland;
  };

  environment = {
    sessionVariables = {
      NIXOS_OZONE_WL = "1";
      MOZ_ENABLE_WAYLAND = "1";
      XDG_SESSION_TYPE = "wayland";
      QT_WAYLAND_DISABLE_WINDOWDECORATION = "1";
    };
    systemPackages = with pkgs; [
      flatpak
      nautilus
      ffmpegthumbnailer
      ffmpeg-headless
      gdk-pixbuf
    ];
  };

  environment.pathsToLink = [
    "share/thumbnailers"
  ];

  services.keyd = {
    enable = true;
    keyboards = {
      default = {
        ids = ["*"]; # Apply to all keyboards
        settings = {
          main = {
            # Tap for Escape, hold for Control
            capslock = "overload(control, esc)";
          };
        };
      };
    };
  };

  # I have no idea what this does.
  environment.etc."libinput/local-overrides.quirks".text = ''
    [Serial Keyboards]
    MatchUdevType=keyboard
    MatchName=keyd virtual keyboard
    AttrKeyboardIntegration=internal
  '';

  services.earlyoom = {
    enable = true;
    freeMemThreshold = 2;
    freeSwapThreshold = 2;
  };

  modules = {
    core.enable = true;
    dbus.enable = true;
    fontconfig.enable = true;
    keyring.enable = true;
    nh.enable = true;
    sudo-rs.enable = true;
    systemd-boot.enable = true;
    xdg.enable = true;
    networkmanager.enable = true;
    tailscale.enable = true;
    zram.enable = true;
    platformio.enable = true;
    easyeffects.enable = true;
    #flatpak.enable = true;
    keyd.enable = true;
    #xampp.enable = true;

    bluetooth.enable = true;
  };

  # Did you read the comment?
  system.stateVersion = "24.11";
}
