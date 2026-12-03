# Checks the running boot against Easy Anti-Cheat Linux v2's requirements
# (https://onlineservices.epicgames.com/news/introducing-easy-anti-cheat-linux-v2).
# Borrowed from https://tangled.org/neoney.tngl.sh/nixus (modules/security/eac/check.sh).
fail=0
ok() { printf '  \033[32mOK\033[0m   %s\n' "$*"; }
bad() {
  printf '  \033[31mFAIL\033[0m %s\n' "$*"
  fail=1
}
warn() { printf '  \033[33mWARN\033[0m %s\n' "$*"; }

echo "EAC Linux v2 readiness"

if [ "$(od -An -t u1 -j4 -N1 /sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c 2>/dev/null | tr -d ' ')" = 1 ]; then
  ok "Secure Boot enabled"
else bad "Secure Boot disabled"; fi

if mokutil --list-enrolled 2>/dev/null | grep -q 'Subject:'; then
  bad "MOKs enrolled (EAC only trusts well-known keys: use UEFI db, never MokList)"
else ok "no MOKs enrolled"; fi

case "$(uname -r)" in
  *cachyos-eac*) ok "running the CachyOS-signed kernel $(uname -r)" ;;
  *) bad "kernel $(uname -r) is not the CachyOS-signed EAC one (boot the fortnite entry)" ;;
esac

if sbverify --list /boot/EFI/systemd/systemd-bootx64.efi >/dev/null 2>&1; then
  ok "systemd-boot in the ESP is signed"
else bad "systemd-boot in the ESP is unsigned"; fi

if [ -e /sys/class/tpm/tpm0 ]; then
  if [ "$(cat /sys/class/tpm/tpm0/tpm_version_major 2>/dev/null)" = 2 ]; then
    ok "TPM 2.0 present"
  else
    bad "TPM present but not 2.0"
  fi
else bad "no TPM (enable AMD fTPM in the firmware)"; fi

# securityfs files always report size 0 (and this one is root-only), so test existence.
if [ -e /sys/kernel/security/tpm0/binary_bios_measurements ]; then
  ok "measured boot event log present"
else bad "no TPM event log"; fi

if grep -q '\[integrity\]' /sys/kernel/security/lockdown 2>/dev/null; then
  ok "lockdown: integrity"
else bad "lockdown: $(cat /sys/kernel/security/lockdown 2>/dev/null || echo unavailable)"; fi

if [ "$(cat /proc/sys/kernel/kexec_load_disabled 2>/dev/null)" = 1 ]; then
  ok "kexec disabled"
else bad "kexec not disabled"; fi

if grep -qw bpf <(tr ',' '\n' </sys/kernel/security/lsm 2>/dev/null); then
  ok "BPF LSM active ($(cat /sys/kernel/security/lsm))"
else bad "BPF LSM not active ($(cat /sys/kernel/security/lsm 2>/dev/null))"; fi

if [ -n "$(ls -A /sys/kernel/iommu_groups 2>/dev/null)" ]; then
  ok "IOMMU groups present"
else bad "no IOMMU groups (enable IOMMU/SVM in the firmware)"; fi

if grep -qw 'iommu.passthrough=0' /proc/cmdline; then
  ok "iommu.passthrough=0"
else bad "iommu.passthrough=0 missing from the kernel command line"; fi

# EAC's checker looks for the literal tokens; intel_iommu=on is a no-op on AMD
# but is still required to be present (same as neoney's reference).
for token in intel_iommu=on amd_iommu=on; do
  if grep -qw "$token" /proc/cmdline; then
    ok "$token"
  else bad "$token missing from the kernel command line"; fi
done

if [ "$(cat /sys/module/module/parameters/sig_enforce 2>/dev/null)" = Y ]; then
  ok "module signature enforcement"
else bad "module.sig_enforce not active"; fi

t=$(cat /proc/sys/kernel/tainted)
if [ $((t & 8192)) -ne 0 ]; then
  bad "kernel tainted by an unsigned module"
else ok "no unsigned modules loaded"; fi

if systemctl is-enabled --quiet easyanticheat_eos.socket 2>/dev/null; then
  ok "easyanticheat_eos.socket enabled"
else warn "easyanticheat_eos.socket not enabled"; fi

if [ -x /usr/local/bin/easyanticheat_eos ]; then
  ok "EAC service binary installed"
else warn "/usr/local/bin/easyanticheat_eos missing (launch a protected game once, or run Epic's EAC setup)"; fi

echo
if [ "$fail" = 0 ]; then
  echo "All checks passed"
else
  echo "Some checks failed"
  exit 1
fi
