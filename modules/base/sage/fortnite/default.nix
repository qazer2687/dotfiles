# Easy Anti-Cheat Linux v2 boot path for Fortnite.
#
# EAC v2 refuses to start unless the whole boot chain is signed by a key on Epic's
# well-known list: the kernel and every loaded module, the UEFI loader, TPM 2.0 with
# measured boot, Secure Boot on with no MOKs, IOMMU enabled without passthrough, lockdown
# `integrity`, kexec disabled and the BPF LSM stacked (https://onlineservices.epicgames.com/news/introducing-easy-anti-cheat-linux-v2,
# https://wiki.cachyos.org/configuration/easy_anti_cheat/).
#
# A plain NixOS config cannot meet the signing requirements: nixpkgs builds kernels with
# an empty CONFIG_MODULE_SIG_KEY, so no nixpkgs kernel or module carries a signature Epic
# recognises. Chaotic-Nyx ships CachyOS's prebuilt EAC kernel and systemd-boot, signed by
# the CachyOS EAC CA which Epic added to that list, so those are booted byte-for-byte and
# everything else on the box stays as it was. Only their *packages* are used: their
# overlay replaces a large part of nixpkgs (mesa, proton, hyprland, kernels, ...) and is
# deliberately not applied here.
#
# The result is a `fortnite` specialisation: an extra systemd-boot entry carrying the
# signed kernel and initrd. Normal boots keep the Cachyos kernel from nix-cachyos-kernel;
# those kernels get signed with your own sbctl db key by the installer hook below, which
# is why Secure Boot can be turned on without breaking the daily-driver entry.
#
# Enrollment is manual (it needs the firmware in Setup Mode and a password):
#   sudo sbctl create-keys
#   sudo sbctl enroll-keys --microsoft
#   nix run github:chaotic-cx/nyx#linux_cachyos-eac-bin.enroll   # appends the CachyOS EAC CA to db
#   sudo nixos-rebuild boot                                       # signs the NixOS kernels
# then turn Secure Boot on in the firmware, boot the `fortnite` entry and run
# `sudo fortnite-check`.
{
  config,
  lib,
  pkgs,
  inputs,
  ...
}:
let
  cfg = config.modules.fortnite;

  chaotic = inputs.chaotic;
  cachyosPkgs = chaotic.legacyPackages.${pkgs.stdenv.hostPlatform.system};

  # The prebuilt CachyOS EAC kernel, exactly as Chaotic-Nyx ships it. `cpupower` is added
  # because Chaotic ships only the kernel: nixpkgs' powerManagement.cpufreq expects
  # kernelPackages.cpupower, which this box uses (cpuFreqGovernor = "performance"), and a
  # userspace cpufreq tool has no opinion about which kernel built it.
  cachyosKernelPackages = cachyosPkgs.linuxPackages_cachyos-eac-bin.extend (
    self: super: {
      cpupower =
        inputs.nix-cachyos-kernel.legacyPackages.${pkgs.stdenv.hostPlatform.system}.linuxPackages-cachyos-latest.cpupower;
    }
  );
  eacKernel = cachyosKernelPackages.kernel;

  # Chaotic's `modules` output only *symlinks* the binary kernel's module tree, and the
  # aggregator behind `system.modulesTree` regenerates the kmod index (`depmod`) only when
  # the version directory is writable - a symlink into the read-only store is not - so the
  # tree ships without `modules.dep` and the initrd's module closure dies on its first
  # `modprobe` ("Module ahci not found"). Materialise the tree once so the aggregator can
  # run its depmod pass (`ahci` & co stay builtin; nvme, amdgpu, ... resolve from their
  # .ko.zst files, which this kernel's kmod loads).
  eacModulesTree = pkgs.runCommand "cachyos-eac-modules-tree" { } ''
    mkdir -p $out/lib/modules
    for d in ${lib.getOutput "modules" eacKernel}/lib/modules/*/; do
      mkdir -p "$out/lib/modules/$(basename "$d")"
      cp -aL "$d/kernel" "$d/modules.builtin" "$d/modules.builtin.modinfo" \
        "$d/modules.order" "$d/modules.cer" "$out/lib/modules/$(basename "$d")/"
    done
  '';

  # Kernel options the signed kernel has to carry for EAC v2 (Chaotic-Nyx' own list).
  missingKernelOptions = builtins.filter (option: !eacKernel.config.isYes option) [
    "EFI_STUB"
    "MODULES"
    "MODULE_SIG"
    "KEXEC_CORE"
    "SECURITYFS"
    "SECURITY_LOCKDOWN_LSM"
    "SECURITY_LANDLOCK"
    "SECURITY_YAMA"
    "INTEGRITY"
    "BPF_LSM"
  ];

  # Files NixOS generates itself, which Secure Boot would reject: the unsigned kernels on
  # the ESP. The loader files are *not* touched - bootctl installs the CachyOS-signed
  # systemd-boot (it prefers `systemd-bootx64.efi.signed`, see bootctl(1)) and re-signing
  # anything that already carries a well-known signature breaks it.
  # `extraInstallCommands` is plain shell text appended to the bootloader installer, so
  # this is a string rather than a script package; everything is absolute-pathed because
  # the installer runs without a populated PATH.
  signEspKernels = ''
    set -uo pipefail
    keys=""
    for d in /etc/secureboot/keys /var/lib/sbctl/keys; do
      [ -e "$d/db/db.key" ] && keys="$d" && break
    done
    if [ -z "$keys" ]; then
      echo "sign-esp: no sbctl keys yet; run 'sudo sbctl create-keys' then rebuild" >&2
      exit 0
    fi
    sbctl=${lib.getExe pkgs.sbctl}
    sbverify=${lib.getExe' pkgs.sbsigntool "sbverify"}
    shopt -s nullglob
    for f in ${lib.escapeShellArg config.boot.loader.efi.efiSysMountPoint}/EFI/nixos/*-bzImage.efi \
             ${lib.escapeShellArg config.boot.loader.efi.efiSysMountPoint}/EFI/nixos/*-kernel.efi; do
      $sbctl verify "$f" >/dev/null 2>&1 && continue
      $sbverify --list "$f" >/dev/null 2>&1 && continue
      $sbctl sign "$f" || echo "sign-esp: could not sign $f" >&2
    done
  '';

  # Reports the running boot against EAC's requirements; run it from the fortnite entry.
  fortniteCheck = pkgs.writeShellApplication {
    name = "fortnite-check";
    runtimeInputs = with pkgs; [
      coreutils
      gnugrep
      kmod
      mokutil
      sbsigntool
      systemd
    ];
    text = builtins.readFile ./check.sh;
  };
in
{
  options.modules.fortnite = {
    enable = lib.mkEnableOption ''
      an Easy Anti-Cheat v2 compatible `fortnite` boot specialisation
      (CachyOS-signed kernel and systemd-boot from Chaotic-Nyx)
    '';

    service.enable =
      lib.mkEnableOption "the Easy Anti-Cheat / Epic Online Services units in the fortnite specialisation"
      // {
        default = true;
        defaultText = lib.literalExpression "true";
      };

    games.enable =
      lib.mkEnableOption "the Epic Games Launcher and Heroic Games Launcher in the fortnite specialisation"
      // {
        default = true;
        defaultText = lib.literalExpression "true";
      };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.boot.loader.systemd-boot.enable;
        message = "modules.fortnite requires boot.loader.systemd-boot.enable: only systemd-boot produces the measured boot log EAC v2 demands (Limine, rEFInd and GRUB are rejected).";
      }
      {
        assertion = config.boot.loader.efi.canTouchEfiVariables;
        message = "modules.fortnite: boot.loader.efi.canTouchEfiVariables must be true so the Secure Boot keys can be enrolled.";
      }
    ];

    # mkForce: the loader *installed by the parent system* is what Secure Boot checks, so
    # it has to be the CachyOS EAC CA-signed systemd-boot on both entries.
    systemd.package = lib.mkForce cachyosPkgs.systemd_cachyos-eac;

    # Their kernel, modules and loader are prebuilt binaries from mirror.cachyos.org.
    nix.settings.substituters = [ "https://nyx-cache.chaotic.cx/" ];
    nix.settings."trusted-public-keys" = [
      "nyx-cache.chaotic.cx:dJxTrgMC3V3cFfyIiBQDQorG6k1LsqurH/srpMSq7qk="
    ];

    boot.loader.systemd-boot.extraInstallCommands = signEspKernels;

    # Each generation now copies two kernels and two initrds to the ESP; 12 generations
    # keeps this 1 GiB ESP comfortable. mkDefault so the host can raise it.
    boot.loader.systemd-boot.configurationLimit = lib.mkDefault 12;

    # sbctl and sbsigntool are also used by the installer hook above and fortnite-check.
    environment.systemPackages = [
      fortniteCheck
      pkgs.sbctl # sudo sbctl create-keys / enroll-keys --microsoft / verify
      pkgs.sbsigntool # sbverify --list
    ]
    ++ lib.optionals cfg.games.enable [
      # The launchers live on the normal boot as well: they are ordinary Flatpak-style
      # GUI programs with no boot requirements, and the fortnite entry inherits them, so
      # installing Epic's games happens on the daily-driver entry.
      pkgs.epic-games-launcher
      pkgs.heroic
    ];

    # Epic's installer writes its service binary to /usr/local/bin, which NixOS does not
    # provide; the directory must exist for the install to succeed.
    systemd.tmpfiles.rules = [
      "d /usr/local/bin 0755 root root -"
    ];

    specialisation.fortnite.configuration =
      { config, ... }:
      {
        # Chaotic's `cachyos-eac` NixOS module is not imported: a module cannot be
        # imported conditionally, and imported into a specialisation its definitions lose
        # to the ones it inherits from the host. Everything it would set is spelled out
        # below instead (kernel, kernel parameters, LSM order, assertions, polkit/pkexec,
        # nix-ld and the EAC socket+service, all adapted from it).
        boot.kernelPackages = lib.mkForce cachyosKernelPackages;

        # landlock first (sbctl uses it), lockdown before the integrity LSM, bpf last:
        # the order EAC v2 wants.
        security.lsm = lib.mkForce [
          "landlock"
          "lockdown"
          "yama"
          "integrity"
          "bpf"
        ];

        assertions = [
          {
            # Same list Chaotic-Nyx asserts: if a future kernel build loses one of these
            # the boot silently stops meeting EAC's requirements.
            assertion = missingKernelOptions == [ ];
            message = "modules.fortnite: the EAC kernel must enable ${
              lib.concatMapStringsSep ", " (o: "CONFIG_${o}") missingKernelOptions
            }.";
          }
          {
            assertion = eacKernel.config.isYes "MODULE_SIG_FORCE";
            message = "modules.fortnite: the EAC kernel must require signed modules (CONFIG_MODULE_SIG_FORCE).";
          }
          {
            assertion = eacKernel.config.isYes "INTEL_IOMMU" || eacKernel.config.isYes "AMD_IOMMU";
            message = "modules.fortnite: the EAC kernel must enable CONFIG_INTEL_IOMMU or CONFIG_AMD_IOMMU.";
          }
          {
            assertion = eacKernel.config.isEnabled "TCG_TPM";
            message = "modules.fortnite: the EAC kernel must enable CONFIG_TCG_TPM.";
          }
        ];

        # mkForce because a specialisation inherits the host's kernelParams, and
        # `split_lock_detect=off` from the amdgpu module is exactly the sort of hardening
        # switch-off EAC v2 looks for (it also drops upstream's `intel_iommu=on`: this box
        # is AMD). amdgpu keeps its tuning flags; `lsm=` is generated from security.lsm.
        boot.kernelParams = lib.mkForce [
          "lockdown=integrity"
          "module.sig_enforce=1"
          # EAC's cmdline check literally wants intel_iommu=on too, even on AMD where it
          # is a harmless no-op (no DMAR table); neoney's reference passes both.
          "intel_iommu=on"
          "amd_iommu=on"
          "iommu.passthrough=0"
          "sysctl.kernel.kexec_load_disabled=1"
          "threadirqs"
          "transparent_hugepage=madvise"
          "amdgpu.gfxoff=0"
          "amdgpu.gpu_recovery=1"
          "noretry=0"
          "amdgpu.ppfeaturemask=0xfffd3fff"
        ];

        # Nothing may build a module against this kernel: any locally built module is
        # signature-rejected, and the prebuilt kernel takes no patches. amdgpu, nvme, ext4
        # and friends are in-tree and signed by CachyOS.
        boot.kernelPatches = lib.mkForce [ ];
        boot.extraModulePackages = lib.mkForce [ ];

        # The initrd closure and /run/current-system/kernel-modules both come from this
        # option; point it at the materialised tree (eacModulesTree) so the aggregator
        # actually runs depmod and both stage 1 and stage 2 can resolve modules.
        system.modulesTree = [ eacModulesTree ];

        # Epic's installer and updater take root through pkexec, which needs a polkit
        # agent in the session; without one the EAC service install fails silently.
        security.polkit = {
          enable = true;
          enablePkexecWrapper = true;
        };

        # Epic's installer also drops its own units in /usr/lib/systemd/system; the
        # directories must exist for the installer to succeed, and the units below take
        # precedence over the vendor ones.
        systemd.tmpfiles.rules = lib.mkAfter [
          "d /usr/lib/systemd/system/sockets.target.d 0755 root root -"
        ];

        # The EAC service binary is a vendored ELF expecting glibc and libsystemd.
        programs.nix-ld = {
          enable = true;
          libraries = [
            config.systemd.package
            pkgs.stdenv.cc.cc.lib
          ];
        };

        # Adapted from Chaotic-Nyx' cachyos-eac module, which adapted it from
        # https://tangled.org/neoney.tngl.sh/nixus (modules/security/eac).
        systemd.sockets.easyanticheat_eos = lib.mkIf cfg.service.enable {
          description = "Easy Anti-Cheat (Epic Online Services) - started when a protected game launches";
          wantedBy = [ "sockets.target" ];
          socketConfig.ListenSequentialPacket = "@easyanticheat_eos";
        };

        systemd.services.easyanticheat_eos = lib.mkIf cfg.service.enable {
          description = "Easy Anti-Cheat (Epic Online Services)";
          requires = [ "easyanticheat_eos.socket" ];
          startLimitIntervalSec = 10;
          startLimitBurst = 20;
          unitConfig.ConditionPathExists = "/usr/local/bin/easyanticheat_eos";
          environment = {
            EAC_MODE_SERVICE = "1";
            NIX_LD = pkgs.stdenv.cc.bintools.dynamicLinker;
            NIX_LD_LIBRARY_PATH = lib.makeLibraryPath [
              config.systemd.package
              pkgs.stdenv.cc.cc.lib
            ];
          };
          serviceConfig = {
            ExecStart = "/usr/local/bin/easyanticheat_eos";
            Type = "notify";
            NonBlocking = true;
            TimeoutStartSec = 10;
          };
        };

      };
  };
}
