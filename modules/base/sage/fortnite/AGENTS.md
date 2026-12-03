# Fortnite / Easy Anti-Cheat v2 on sage

This module makes host **sage** able to boot a dedicated Easy Anti-Cheat (EAC) v2
environment so Fortnite (Linux beta, launched 2026-12-02) runs, while leaving the
normal daily-driver system untouched. It works as of 2026-12-03: the game launches
and plays.

`default.nix` is intentionally comment-free; **all** reasoning, traps and history
live here.

---

## What EAC v2 demands

EAC v2 refuses to start unless the whole boot chain is trustworthy by Epic's rules
(https://onlineservices.epicgames.com/news/introducing-easy-anti-cheat-linux-v2,
https://wiki.cachyos.org/configuration/easy_anti_cheat/):

- kernel **and every loaded module** signed by a key on Epic's well-known list;
- UEFI boot loader signed/measured; TPM 2.0 with measured boot;
- Secure Boot **on**, no MOKs (keys go in **db**, never MOK);
- IOMMU on and strict DMA: `iommu.passthrough=0` and literal cmdline tokens
  `intel_iommu=on` **and** `amd_iommu=on`;
- `lockdown=integrity`, kexec disabled, BPF LSM stacked last;
- systemd-boot (only it produces the measured boot log; GRUB/Limine/rEFInd rejected).

Why stock NixOS can't do this: nixpkgs builds kernels with an empty
`CONFIG_MODULE_SIG_KEY`, so no nixpkgs kernel or module carries a signature Epic
recognises. The answer is Chaotic-Nyx's (`github:chaotic-cx/nyx/nyxpkgs-unstable`)
prebuilt **CachyOS EAC kernel** `linuxPackages_cachyos-eac-bin` plus
`systemd_cachyos-eac`, signed by the CachyOS EAC CA which Epic added to its list.
Those binaries are booted byte-for-byte from `https://nyx-cache.chaotic.cx/`
(trusted key `nyx-cache.chaotic.cx:dJxTrgMC3V3cFfyIiBQDQorG6k1LsqurH/srpMSq7qk=`).

## Architecture of the module

- Everything lives in `modules/base/sage/fortnite/` (auto-imported by the sage
  module aggregator — **not** `modules/fortnite`). Host wiring:
  `hosts/sage/default.nix` sets `modules.fortnite.enable`; home wiring goes
  `flake/sage/default.nix` → `homes/sage/default.nix` → `modules/home/sage/*`.
- It creates a **`fortnite` specialisation** (extra systemd-boot entry) carrying
  the signed kernel/initrd, strict kernelParams, LSM order, EAC socket+service,
  polkit and nix-ld.
- **The fortnite entry is the default boot entry.** NixOS writes `default <id>`
  into `/boot/loader/loader.conf` pointing at whichever *toplevel* you rebuilt
  (always the base system). `extraInstallCommands` therefore rewrites
  `loader.conf`'s `default` line to the freshly written fortnite entry after each
  install. Matching trick: pick the max `version N` across
  `/boot/loader/entries/nixos-*.conf` (that's the generation just built), then
  select the entry whose title contains `(fortnite) (Generation N `.
- **Normal boots still work with Secure Boot on**: the same installer hook signs
  every NixOS-built kernel on the ESP (`EFI/nixos/*-bzImage.efi`,
  `*-kernel.efi`) with the machine's own sbctl db key. Initrds need no signature
  (UEFI only verifies executed binaries). The loader itself is CachyOS-signed
  (`bootctl` prefers `systemd-bootx64.efi.signed`); the CachyOS EAC CA was
  enrolled into **db**.
- The base kernel is cachyos-latest (via the `nix-cachyos-kernel` flake input);
  only the specialisation swaps to the EAC binary kernel.
- Epic Games Launcher / Heroic are installed on the *normal* boot too (they are
  ordinary Flatpak-style GUI apps; the fortnite entry inherits them).
- The Epic launcher runs inside **Bottles** (Flatpak) + Proton. Its EAC setup
  helper escapes Proton's seccomp via `systemd-run --user` and then uses pkexec —
  which requires a **polkit agent in the user session**: `hyprpolkitagent` is
  autostarted via `hl.exec_cmd` in the home hyprland config
  (`modules/home/sage/hyprland/default.nix`). Without it pkexec fails silently
  and the EAC service install breaks ("pkexec auth failed", EAC error "2").

## Why a specialisation at all (even though it is now the default entry)

1. The EAC boot is hostile to normal use: `module.sig_enforce=1` forbids *any*
   locally built kernel module (no DKMS, no kernel patches — hence
   `boot.kernelPatches`/`boot.extraModulePackages` are `mkForce [ ]`).
2. The EAC kernel is a foreign prebuilt binary shipping only in-tree modules.
3. Blast radius: if Epic's runtime breaks a boot, only this entry dies.
4. Strictest hardening runs only when a cheat-sensitive game demands it.
   To boot the plain system instead: pick the entry without `(fortnite)` in the
   systemd-boot menu (ESC at boot; `boot.loader.timeout = 0`).

## Deliberately NOT done

- Chaotic-Nyx's **overlay is not imported** — it replaces much of nixpkgs (mesa,
  proton, hyprland, kernels…). Only their packages are referenced.
- Chaotic's `cachyos-eac` NixOS module (`modules/nixos/cachyos-eac.nix`) is not
  imported either: a module can't be imported conditionally, and imported into a
  specialisation its definitions lose to inherited host settings. Everything it
  would set is spelled out explicitly instead.
- MOK is never used (EAC rejects enrolled MOKs); keys go into db only.
- Loader files on the ESP are never re-signed — re-signing something that already
  carries a well-known signature breaks it.

## Traps found the hard way (do not re-learn these)

- **Initrd "Module ahci not found"**: Chaotic's `modules` output only *symlinks*
  the kernel module tree; the `system.modulesTree` aggregator runs its `depmod`
  pass only when the version dir is writable, so the tree ships without
  `modules.dep`. Fix: `eacModulesTree` (`runCommand` doing `cp -aL` of the tree)
  assigned to `system.modulesTree` inside the specialisation. `.ko.zst` modules
  are fine (the kernel's kmod has ZSTD).
- **nix.conf keys must be kebab-case quoted**: `nix.settings."trusted-public-keys"`.
  The camelCase spelling silently lands verbatim in nix.conf and nix 2.35 rejects
  it. Host runs nix 2.35.6.
- **EAC's cmdline checker scans `/proc/cmdline` for literal tokens**: it wants
  `intel_iommu=on` even on AMD, where it is an inert no-op (kernel logs the
  harmless `AMD-Vi: Unknown option - 'on'`). And `iommu.passthrough=0` is the
  *required* value — EAC wants strict DMA mapping; "passthrough" here means
  "bypass IOMMU", so 0 (do not bypass) is what passes.
- **`split_lock_detect=off`** (set by the amdgpu host module) is exactly the kind
  of hardening switch-off EAC looks for; the specialisation `mkForce`s the whole
  kernelParams list to drop it (and inherits amdgpu tuning flags deliberately).
- **pkexec without a polkit agent** fails silently → EAC service install fails.
  A Hyprland session has no agent by default; hyprpolkitagent fixes it. Lua
  comments in the Hyprland config use `--`, not `#` (a `#` comment there broke
  the config once).
- **"`Failed to find NixOS closure`" at boot was transient**: it happened when a
  reboot raced the tail of `nixos-rebuild` (the ESP entry referenced a closure
  still being finished). Files were identical to a bootable generation. A fresh
  rebuild + reboot fixed it. Verify such reports by comparing ESP entry files and
  closure links (`/nix/var/nix/profiles/system-N-link`,
  `<toplevel>/specialisation/fortnite`) before assuming a config bug. The ESP is
  root-only; diagnostic scripts must be run as root by the user.
- **Do not build full system toplevels on this box** (`nix build` of the flake
  crashes: needs ~33 GB RAM). Verify with cheap `nix eval` or single small
  derivations; hand builds/rebuilds to the user.
- A specialisation entry's `init=` points at the **child** toplevel store path
  (e.g. `…/init` of a separate `nixos-system-sage-…` path), *not*
  `<parent>/specialisation/fortnite/init` — don't grep for the latter when
  identifying entries on the ESP.
- `boot.loader.systemd-boot.default` no longer exists in this nixpkgs; the
  default entry is chosen by installer `--default-config` matching, so only the
  loader.conf rewrite in `extraInstallCommands` can change it. Boot counting
  (`boot.loader.systemd-boot.bootCounting`) is off here, so loader.conf has a
  plain single `default nixos-<hash>.conf` line.

## Runtime pieces to know about

- Epic's installer writes `/usr/local/bin/easyanticheat_eos` (tmpfiles rule
  creates the dir) and drops vendor units into `/usr/lib/systemd/system`
  (`sockets.target.d` dir rule exists; the module's `/etc` units shadow the
  vendor ones).
- Authorized users: `/var/lib/easyanticheat_eos/authorizedusers/<uid>`; setup log:
  `~/.cache/com.epicgames.easyanticheat/service.log`. A failed EAC setup shows up
  as a Fortnite launch error, not a ban.
- The EAC binary is a vendored ELF → needs `programs.nix-ld` (systemd + glibc)
  and the socket/service pair adapted from Chaotic/neoney
  (`https://tangled.org/neoney.tngl.sh/nixus`, modules/security/eac). Socket:
  `ListenSequentialPacket=@easyanticheat_eos`; service: `Type=notify`.
- `check.sh` (this dir) is installed as **`sudo fortnite-check`**: reports the
  running boot against EAC's requirements (kernel cmdline tokens, Secure Boot,
  no MOKs, module signature enforcement, IOMMU groups etc.). Run it from the
  fortnite entry.
- Kernel assertions guard against a future Chaotic build losing CONFIG options
  (MODULE_SIG_FORCE, IOMMU, TCG_TPM, BPF_LSM …).
- ESP budget: each generation copies ~2 kernels + 2 initrds;
  `configurationLimit` is `mkDefault 12` to keep the 1 GiB ESP comfortable.

## Enrollment runbook (manual, one-time, needs firmware Setup Mode)

```sh
sudo sbctl create-keys
sudo sbctl enroll-keys --microsoft
nix run github:chaotic-cx/nyx#linux_cachyos-eac-bin.enroll   # CachyOS EAC CA into db
sudo nixos-rebuild boot --flake ~/Projects/dotfiles#sage      # signs NixOS kernels
# then enable Secure Boot + IOMMU + fTPM in firmware
```

Verified host state: systemd-boot 262.2, ESP at `/boot`, AMD RX 9070 XT
(amdgpu), TPM2 enabled, root on `nvme0n1p2` (no LUKS), hyprland session.
`nvme1n1` is `/mnt/backups` — **important backups, never touch it**; ignore the
Windows install and other disks for this work.

## Housekeeping

- Rebuild everything with `sudo nixos-rebuild switch --flake ~/Projects/dotfiles#sage`
  (home-manager is a NixOS module there; no separate home-manager command).
- Repo branch: `v9` (tracking `origin/v9`). Work is committed+pushed there.
- `modules/home/sage/waybar/default.nix` is intentionally left dirty — do not
  commit or revert it.
- `/etc/nixos/configuration.nix` on the host is a stale template — **do not edit
  it**; the live config is the flake at `~/Projects/dotfiles`.
