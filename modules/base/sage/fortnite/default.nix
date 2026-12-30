# See AGENTS.md in this directory for the full documentation.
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

  cachyosKernelPackages = cachyosPkgs.linuxPackages_cachyos-eac-bin.extend (
    self: super: {
      cpupower =
        inputs.nix-cachyos-kernel.legacyPackages.${pkgs.stdenv.hostPlatform.system}.linuxPackages-cachyos-latest.cpupower;
    }
  );
  eacKernel = cachyosKernelPackages.kernel;

  eacModulesTree = pkgs.runCommand "cachyos-eac-modules-tree" { } ''
    mkdir -p $out/lib/modules
    for d in ${lib.getOutput "modules" eacKernel}/lib/modules/*/; do
      mkdir -p "$out/lib/modules/$(basename "$d")"
      cp -aL "$d/kernel" "$d/modules.builtin" "$d/modules.builtin.modinfo" \
        "$d/modules.order" "$d/modules.cer" "$out/lib/modules/$(basename "$d")/"
    done
  '';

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

  defaultFortniteEntry = ''
    set -uo pipefail
    shopt -s nullglob
    esp=${lib.escapeShellArg config.boot.loader.efi.efiSysMountPoint}
    grep=${lib.getExe pkgs.gnugrep}
    sed=${lib.getExe pkgs.gnused}
    sort=${lib.getExe' pkgs.coreutils "sort"}
    tail=${lib.getExe' pkgs.coreutils "tail"}
    cut=${lib.getExe' pkgs.coreutils "cut"}
    basename=${lib.getExe' pkgs.coreutils "basename"}
    gen=$($grep -h '^version ' "$esp/loader/entries/"nixos-*.conf | $sort -k2,2 -n | $tail -n1 | $cut -d' ' -f2)
    if [ -n "$gen" ]; then
      for e in "$esp/loader/entries/"nixos-*.conf; do
        if $grep -q "(fortnite) (Generation $gen " "$e"; then
          $sed -i "s|^default .*|default $($basename "$e")|" "$esp/loader/loader.conf"
          break
        fi
      done
    fi
  '';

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

    systemd.package = lib.mkForce cachyosPkgs.systemd_cachyos-eac;

    nix.settings.substituters = [ "https://nyx-cache.chaotic.cx/" ];
    nix.settings."trusted-public-keys" = [
      "nyx-cache.chaotic.cx:dJxTrgMC3V3cFfyIiBQDQorG6k1LsqurH/srpMSq7qk="
    ];

    boot.loader.systemd-boot.extraInstallCommands = defaultFortniteEntry + signEspKernels;

    boot.loader.systemd-boot.configurationLimit = lib.mkDefault 12;

    environment.systemPackages = [
      fortniteCheck
      pkgs.sbctl
      pkgs.sbsigntool
    ]
    ++ lib.optionals cfg.games.enable [
      pkgs.epic-games-launcher
      pkgs.heroic
    ];

    systemd.tmpfiles.rules = [
      "d /usr/local/bin 0755 root root -"
    ];

    specialisation.fortnite.configuration =
      { config, ... }:
      {
        boot.kernelPackages = lib.mkForce cachyosKernelPackages;

        security.lsm = lib.mkForce [
          "landlock"
          "lockdown"
          "yama"
          "integrity"
          "bpf"
        ];

        assertions = [
          {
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

        boot.kernelParams = lib.mkForce [
          "lockdown=integrity"
          "module.sig_enforce=1"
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
          "root=fstab"
        ];

        boot.kernelPatches = lib.mkForce [ ];
        boot.extraModulePackages = lib.mkForce [ ];

        system.modulesTree = [ eacModulesTree ];

        security.polkit = {
          enable = true;
          enablePkexecWrapper = true;
        };

        systemd.tmpfiles.rules = lib.mkAfter [
          "d /usr/lib/systemd/system/sockets.target.d 0755 root root -"
        ];

        programs.nix-ld = {
          enable = true;
          libraries = [
            config.systemd.package
            pkgs.stdenv.cc.cc.lib
          ];
        };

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
