#!/usr/bin/env bash
set -euo pipefail
here=$(realpath "$1")/check
root=$(realpath "$1")
out="$root/out"
dest="$root/kernel-report"
mkdir -p "$out" "$dest" "$here"
cp ut/u32/{audit.py,sources.json} "$here/"
# This LSM backport enables AppArmor in lsm.c instead of the legacy knob.
grep -Fq 'static int apparmor_enabled __lsm_ro_after_init = 1;' "$root/kernel_xiaomi_sm8250/security/apparmor/lsm.c"
sed '/^CONFIG_SECURITY_APPARMOR_BOOTPARAM_VALUE=/d' ut/u1/ubuntu.config ut/u23/halium.config > "$here/ubuntu.config"
echo 'CONFIG_DEFAULT_SECURITY_APPARMOR=y' >> "$here/ubuntu.config"
python3 "$here/audit.py" "$root"
cd "$root/kernel_xiaomi_sm8250"
# U39e: match upstream Linux v6.6 include/linux/lsm_hook_defs.h.
# Unhandled parameters must reach the filesystem, including "source".
# Preserve all security modules, their order and explicit decisions.
python3 - <<'PATCH'
from pathlib import Path
p = Path("include/linux/lsm_hook_defs.h")
s = p.read_text()
old = "LSM_HOOK(int, 0, fs_context_parse_param,"
if s.count(old) != 1 or "if (ret != -ENOPARAM)" not in Path("fs/fs_context.c").read_text():
    raise SystemExit("unexpected filesystem parameter ABI")
p.write_text(s.replace(old, old.replace(", 0,", ", -ENOPARAM,")))
PATCH
git diff --check
git diff -- include/linux/lsm_hook_defs.h | tee "$dest/u39e-param.patch"
export ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- CROSS_COMPILE_ARM32=arm-linux-gnueabi- LLVM_IAS=1
export CLANG_TRIPLE=aarch64-linux-gnu- LLVM=1
cfg=arch/arm64/configs/vendor
bash scripts/kconfig/merge_config.sh -m -O "$out" "$cfg/kona-perf_defconfig" "$cfg/debugfs.config" \
  "$cfg/xiaomi/sm8250-common.config" "$cfg/xiaomi/lmi.config" "$here/ubuntu.config"
make O="$out" olddefconfig
python3 "$here/audit.py" "$root" --config "$out/.config" | tee "$out/audit.json"
grep -E '^CONFIG_LSM="([^"]*,)?apparmor(,|")' "$out/.config"
grep -E '^CONFIG_(BPF_LSM|SECURITY_APPARMOR|SECURITY_SELINUX|LSM)=' "$out/.config"
for symbol in DEVTMPFS FHANDLE SYSVIPC IPC_NS NET_NS PID_NS USER_NS UTS_NS VT; do
    grep -Fx "CONFIG_${symbol}=y" "$out/.config"
done
cp "$out/audit.json" "$dest"
cp "$out/.config" "$dest/resolved.config"
cd "$root/kernel_xiaomi_sm8250"
export ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- CROSS_COMPILE_ARM32=arm-linux-gnueabi- LLVM_IAS=1
export CLANG_TRIPLE=aarch64-linux-gnu- LLVM=1
for task in dtbs Image modules; do
    log="$root/$task.log"
    if ! make -j"$(nproc)" O="$out" "$task" >"$log" 2>&1; then
        grep -Ei 'error:|error [0-9]|undefined reference|No rule|not found' "$log" | head -35 || true
        tail -30 "$log"
        exit 1
    fi
    tail -3 "$log"
    if [[ "$task" == dtbs ]]; then
        dt="$out/arch/arm64/boot/dts/vendor/qcom"
        for f in kona.dtb kona-v2.dtb kona-v2.1.dtb lmi-sm8250-overlay.dtbo; do
            fdtget -l "$dt/$f" / >/dev/null
            cp "$dt/$f" "$dest/"
        done
        fdtget "$dest/lmi-sm8250-overlay.dtbo" / model | grep -i lmi
    fi
done
cp "$out/arch/arm64/boot/Image" "$dest"
readelf -h "$out/vmlinux" | grep -E 'Machine:.*AArch64'
find "$out" -name '*.ko' -printf '%P\n' | sort >"$dest/modules.list"
test -s "$dest/modules.list"
tar -C "$out" -cf "$dest/modules.tar" -T "$dest/modules.list"
make -s O="$out" kernelrelease >"$dest/release.txt"
for f in "$dest"/*.dtb; do
    fdtoverlay -i "$f" -o "$root/check.dtb" "$dest/lmi-sm8250-overlay.dtbo"
done
cd "$dest"
sha256sum * >SHA256SUMS
cat SHA256SUMS
