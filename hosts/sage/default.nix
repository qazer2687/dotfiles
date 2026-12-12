{
  pkgs,
  lib,
  inputs,
  ...
}: {
  imports = [
    ../../hardware/sage
  ];

  networking.hostName = "sage";

  # Apps like Vesktop sometimes replace a managed config file with their own; move the
  # stray file aside and relink instead of failing home-manager activation.
  home-manager.backupFileExtension = "bak";

  users.users = {
    alex = {
      isNormalUser = true;
      extraGroups = ["networkmanager" "wheel" "video" "audio" "dialout" "docker" "ydotool"];
      shell = pkgs.fish;
      hashedPassword = "$6$qRDf73LqqlnrtGKd$fwNbmyhVjAHfgjPpM.Wn8YoYVbLRq1oFWN15fjP3b.cVW8Dv3s/7q8NY4WBYY7x1Xe71S.AHpuqL1PY6IJe0x1";
    };
  };

  programs.ydotool.enable = true;

  programs.fish.enable = true;

  boot = {
    kernelParams = [
      # Quiet boot.
      #"quiet"
      #"splash"
      #"vt.global_cursor_default=0"
      #"systemd.show_status=false"
      #"udev.log_level=3"
      #"console=/dev/null"

      # Can help IRQ handling distribution and reduce latency under mixed load.
      "threadirqs"

      # Full preempt is enabled by my current cachy kernel but should be a flag if the kernel is not using it by default.

      # Prevents performance hits/stuttering.
      "split_lock_detect=off"

      # THP "always" made Linux compact GPU-mapped pages during Strata's
      # conversation-cache parks, causing 34-45 s AMD KFD queue evictions.
      "transparent_hugepage=madvise"
    ];
    # Disable WiFi driver.
    blacklistedKernelModules = ["mt7921e"];
    #consoleLogLevel = 3;
    #initrd.verbose = false;

    # nixpkgs now always uses a systemd initrd; scripted initrd was removed.

    kernel.sysctl = {
      # Quiet boot.
      #"kernel.printk" = "0 0 0 0";

      "vm.max_map_count" = 2147483642;

      # Swap proactively into zram (fast, in-RAM) with the /swapfile NVMe tier
      # as overflow. swappiness=1 deferred swapping until reclaim was already
      # failing, which produced the zram write-error death spiral.
      "vm.swappiness" = "100";

      # No swap readahead: zram refaults are random-access, and the default
      # cluster size decompresses 8 pages per single-page fault. Same as jet.
      "vm.page-cluster" = "0";

      # Queue discipline algorithm for traffic control (CAKE reduces bufferbloat and latency).
      "net.core.default_qdisc" = "cake";

      # TCP congestion control algorithm (BBR provides better throughput and lower latency).
      "net.ipv4.tcp_congestion_control" = "bbr";

      # Lockup detection: log the exact stuck function and reboot instead of requiring a forced poweroff.
      # A detected hang panics the kernel, and kernel.panic=10 reboots 10s later.
      "kernel.hardlockup_panic" = "1";
      "kernel.softlockup_panic" = "1";
      "kernel.hung_task_panic" = "1";
      "kernel.hung_task_timeout_secs" = "60";
      "kernel.panic" = "10";
    };
    kernelPackages = inputs.nix-cachyos-kernel.legacyPackages.x86_64-linux.linuxPackages-cachyos-latest;

    # The shared systemd-boot module disables this for asahi (macOS firmware); this box is
    # a normal PC and Secure Boot key enrollment needs to write the EFI variables.
    loader.efi.canTouchEfiVariables = lib.mkForce true;
  };

  boot.supportedFilesystems = ["nfs"];

  fileSystems."/mnt/backups" = {
    device = "/dev/disk/by-uuid/36cbbcf7-9398-43c8-ba34-f3655a7f7e2c";
    fsType = "ext4";
    options = ["defaults" "noatime"];
  };

  # Overflow tier for zram: when the zram pool fills, pages go to NVMe instead
  # of failing. Zram write errors under exhaustion turned memory pressure into
  # a reclaim livelock (kswapd0 allocation failures, hard-lockup panics).
  # Priority stays below zramSwap.priority (5) so zram fills first; size is
  # MiB and NixOS creates + mkswaps the file automatically on first activation.
  swapDevices = [
    {
      device = "/swapfile";
      size = 16384;
      priority = 1;
    }
  ];

  /*
  fileSystems."/mnt/storage" = {
    device = "fern:/mnt/storage";
    fsType = "nfs";
    options = [
      "x-systemd.automount"
      "noauto"
      "_netdev"
      "x-systemd.requires=network-online.target"
      "x-systemd.after=network-online.target"
      "x-systemd.mount-timeout=10"
      "nofail"
    ];
  };
  */

  # Use the "Latency-criticality Aware Virtual Deadline" scheduler for lower latency.
  # services.scx was replaced by services.scx-loader in nixpkgs.
  services.scx-loader = {
    enable = true;
    config.default_sched = "scx_lavd";
  };

  # This host enables amd_pstate/EPP which means that schedutil is not exposed
  # as a governor and the system defaults to powersave. I set the performance governer to
  # bias EPP towards performance.
  powerManagement.cpuFreqGovernor = "performance";

  services.udev = {
    extraRules = ''
      # ESP32-CYD2USB Support
      SUBSYSTEM=="tty", ATTRS{idVendor}=="1a86", ATTRS{idProduct}=="7523", SYMLINK+="ttyUSB0", MODE="0666", GROUP="dialout"

      # Boxflat Moza Support
      # TAG+="uaccess" does not work in extraRules.
      # https://github.com/NixOS/nixpkgs/issues/308681.
      SUBSYSTEM=="tty", KERNEL=="ttyACM*", ATTRS{idVendor}=="346e", ACTION=="add", MODE="0666"


      # Vial Support
      KERNEL=="hidraw*", SUBSYSTEM=="hidraw", ATTRS{serial}=="*vial:f64c2b3c*", MODE="0660", GROUP="users", TAG+="uaccess", TAG+="udev-acl"
    '';
    packages = [
      pkgs.platformio-core
      pkgs.openocd
    ];
  };

  systemd.settings.Manager.DefaultLimitNOFILE = "524288";
  security.pam.loginLimits = [
    # Esync compatibility.
    {
      domain = "alex";
      type = "hard";
      item = "nofile";
      value = "524288";
    }
    # Real-Time Priortiy
    {
      domain = "alex";
      type = "-";
      item = "rtprio";
      value = "99";
    }
  ];

  systemd.network.wait-online.enable = false;
  systemd.services.NetworkManager-wait-online.enable = false;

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

  # Nautilus trash support.
  services.gvfs.enable = true;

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
    # home-manager and any native plugins. Loading a plugin into a different
    # Hyprland revision leaves its `hl.plugin` namespace nil.
    package = inputs.hyprland.packages.${pkgs.stdenv.hostPlatform.system}.hyprland;
    portalPackage = inputs.hyprland.packages.${pkgs.stdenv.hostPlatform.system}.xdg-desktop-portal-hyprland;
  };

  environment = {
    sessionVariables = {
      NIXOS_OZONE_WL = "1";
      MOZ_ENABLE_WAYLAND = "1";
      XDG_SESSION_TYPE = "wayland";
      QT_WAYLAND_DISABLE_WINDOWDECORATION = "1";
      AMD_VULKAN_ICD = "RADV";
      # OPENCODE_ENABLE_EXA was a V1 flag. V2 reads websearch.provider from
      # opencode.json and the key from EXA_API_KEY (home-manager + sops).
      # Opt out of CLI telemetry, including the skills/caveman CLIs.
      DO_NOT_TRACK = "1";

      # Use qwerty inside of gamescope sessions. Set via lutris environment variables to enable per-game colemak.
      XKB_DEFAULT_LAYOUT = "us";
      #XKB_DEFAULT_VARIANT = "colemak";
    };
    # Required for nix-flatpak to work. Not in home-manager because of gmodena/nix-flatpak#33.
    systemPackages = [pkgs.flatpak pkgs.nfs-utils];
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
    easyeffects.enable = true;
    keyd.enable = true;
    zram.enable = true;

    # Gaming
    gamemode.enable = true;
    pipewire.enable = true;
    steam.enable = true;
    amdgpu.enable = true;
    flatpak.enable = true;
    gamescope.enable = true;
    opentrack.enable = false;
    beammp.enable = true;
    fortnite.enable = true; # Easy Anti-Cheat v2 boot specialisation

    # AI
    #ollama.enable = true;
    #llamacpp.enable = true;
  };

  programs.nix-ld.enable = true;
  virtualisation.docker.enable = true;

  # Tailscale is the way this box is reached and the inference server is advertised
  # through it, so a rebuild must not flap the tunnel. The units are then not
  # restarted when their definition changes: a new Tailscale version only takes
  # effect at the next boot, or after `systemctl restart tailscaled`.
  systemd.services.tailscale.restartIfChanged = false;
  systemd.services.tailscaled.restartIfChanged = false;

  # The 5% ext4 root reserve wastes ~93G on a single-user desktop; drop it to 1%.
  systemd.services.lower-root-reserve = {
    description = "Ensure / has a 1% ext4 root reserve";
    wantedBy = [ "multi-user.target" ];
    after = [ "local-fs.target" ];
    serviceConfig = { Type = "oneshot"; RemainAfterExit = true; };
    path = [ pkgs.e2fsprogs pkgs.util-linux pkgs.gawk ];
    script = ''
      dev=$(findmnt -no SOURCE /)
      read -r t r <<< "$(tune2fs -l "$dev" | awk '/^ *Block count:/{t=$3} /^ *Reserved block count:/{r=$4} END{print t, r}')"
      if [ -n "$t" ] && [ $((r * 100)) -gt "$t" ]; then
        tune2fs -m 1 "$dev"
      fi
    '';
  };

  # Did you read the comment?
  system.stateVersion = "25.05";
}
