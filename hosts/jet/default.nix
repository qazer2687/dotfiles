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
      "zswap.enabled=1"
      "zswap.max_pool_percent=50"

      # Quiet boot.
      #"quiet"
      #"splash"
      #"vt.global_cursor_default=0"
      #"systemd.show_status=false"
      #"udev.log_level=3"
    ];
    kernel.sysctl = {
      # Swap aggressively into zram (cheap, in-RAM); no swap readahead.
      "vm.swappiness" = 100;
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
    zram.enable = false;
    platformio.enable = true;
    easyeffects.enable = true;
    #flatpak.enable = true;
    keyd.enable = true;
    #xampp.enable = true;

    bluetooth.enable = true;
  };

  # The BCM4387 Wi-Fi firmware wedges across every s2idle resume: the chip
  # comes back with corrupt state, scans return garbage (the kernel logs
  # "brcmf_cfg80211_escan_handler: invalid event data length") and every
  # association attempt is then rejected by the AP with status_code=16,
  # which NetworkManager surfaces as a wrong password. Only reloading the
  # driver clears it (a reboot of course does too). Open upstream firmware
  # bug with no fix yet: https://github.com/AsahiLinux/linux/issues/439
  #
  # Workaround, same shape as omacom/omarchy-mac#255: a oneshot service
  # ordered after suspend.target, which is only reached once the machine is
  # back up, so it runs after resume without blocking the resume itself. It
  # waits to see whether Wi-Fi comes back on its own and only reloads
  # brcmfmac when the wedge signature shows up, so it is a no-op when the
  # bug doesn't bite and stops acting by itself if the firmware bug is ever
  # fixed.
  systemd.services.brcmfmac-resume-fix = {
    description = "Reload brcmfmac if Wi-Fi wedged after resume (AsahiLinux/linux#439)";
    after = [
      "suspend.target"
      "hibernate.target"
      "NetworkManager.service"
    ];
    wantedBy = [
      "suspend.target"
      "hibernate.target"
    ];
    path = with pkgs; [
      kmod
      networkmanager
      systemd
      gnugrep
      gawk
      coreutils
    ];
    serviceConfig = {
      Type = "oneshot";
      TimeoutStartSec = 120;
      ExecStart = pkgs.writeShellScript "brcmfmac-resume-fix" ''
        WAIT_BEFORE=12 # backstop: reload anyway if Wi-Fi is still not up after this
        WAIT_AFTER=30 # seconds to wait for a reconnect after a reload
        REJECTS=2 # ASSOC-REJECT status_code=16 events that confirm a wedge

        START=$(date '+%Y-%m-%d %H:%M:%S')

        wedged() {
          n=$(journalctl --since "$START" -t wpa_supplicant --no-pager 2>/dev/null |
            grep -c 'CTRL-EVENT-ASSOC-REJECT.*status_code=16')
          [ "$n" -ge "$REJECTS" ]
        }

        wifi_iface() {
          nmcli -t -f DEVICE,TYPE device status 2>/dev/null |
            awk -F: '$2 == "wifi" { print $1; exit }'
        }

        wifi_state() {
          nmcli -t -f DEVICE,STATE device status 2>/dev/null |
            awk -F: -v d="$1" '$1 == d { print $2; exit }'
        }

        if [ "$(nmcli radio wifi 2>/dev/null)" = "disabled" ]; then
          echo "Wi-Fi radio is disabled, nothing to do"
          exit 0
        fi

        IFACE=$(wifi_iface)
        if [ -z "$IFACE" ]; then
          IFACE=wlan0
        fi

        state=none
        i=0
        while [ "$i" -lt "$WAIT_BEFORE" ]; do
          state=$(wifi_state "$IFACE")
          if [ "$state" = "connected" ]; then
            echo "Wi-Fi back after $i s on $IFACE; no reload needed"
            exit 0
          fi
          if wedged; then
            echo "Wedged firmware confirmed after $i s (iface=$IFACE state=$state); reloading brcmfmac"
            break
          fi
          i=$((i + 1))
          sleep 1
        done

        if [ "$i" -ge "$WAIT_BEFORE" ]; then
          echo "Wi-Fi not back after $WAIT_BEFORE s (iface=$IFACE state=$state); reloading brcmfmac"
        fi

        # brcmfmac_wcc depends on brcmfmac, so it has to go first.
        if ! modprobe -r brcmfmac_wcc brcmfmac; then
          echo "failed to unload brcmfmac"
          exit 1
        fi
        sleep 1
        if ! modprobe brcmfmac; then
          echo "failed to reload brcmfmac"
          exit 1
        fi
        echo "brcmfmac reloaded; waiting for NetworkManager to reconnect"

        i=0
        while [ "$i" -lt "$WAIT_AFTER" ]; do
          IFACE=$(wifi_iface)
          if [ -z "$IFACE" ]; then
            IFACE=wlan0
          fi
          state=$(wifi_state "$IFACE")
          if [ "$state" = "connected" ]; then
            echo "reconnected $i s after reload on $IFACE"
            exit 0
          fi
          i=$((i + 1))
          sleep 1
        done

        echo "still not connected $WAIT_AFTER s after reload (iface=$IFACE state=$state)"
        exit 1
      '';
    };
  };

  # Did you read the comment?
  system.stateVersion = "24.11";
}
